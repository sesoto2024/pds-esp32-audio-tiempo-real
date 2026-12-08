#include <stdio.h>
#include <string.h>
#include <math.h>
#include <stdint.h>
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "freertos/semphr.h"
#include "driver/i2s_std.h"

#if defined(__has_include)
#if __has_include("esp_timer.h")
#include "esp_timer.h"
#else
#include <time.h>
static inline int64_t esp_timer_get_time(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000000LL + (int64_t)ts.tv_nsec / 1000LL;
}
#endif
#else
#include "esp_timer.h"
#endif

#include "esp_log.h"

// =========================================================
// 1. ASIGNACIÓN DE PINES (Mismo cableado de Etapa 1)
// =========================================================
#define I2S_BCLK       8  // SCK (Mic) y BCLK (Amp)
#define I2S_WS         3  // WS (Mic) y LRC (Amp)
#define I2S_DIN        4  // SD (Mic) -> entrada
#define I2S_DOUT       9  // DIN (Amp) -> salida

// =========================================================
// 2. PARÁMETROS DE ANÁLISIS ESPECTRAL (ETAPA 2)
// =========================================================
#define SAMPLE_RATE    16000
#define N_FFT          1024
#define HOP_SIZE       512    // Solapamiento del 50% para STFT
#define DMA_BLOCK      256    // Tamaño de lectura I2S

// Selección de ventana (0 = Rectangular, 1 = Hann, 2 = Hamming)
#define WINDOW_TYPE    0

// Modo de salida por puerto serie:
// 0 = Monitor de texto (Detector de Nota/Tono + Tiempo de cómputo ms + FPS)
// 1 = Volcado CSV de la STFT (para graficar Espectro/Espectrograma en Python/MATLAB)
#define SERIAL_MODE    1

#define MIC_GAIN       2.0f
#define DC_R           0.995f

#ifndef M_PI
#define M_PI 3.14159265358979323846f
#endif

static const char *TAG = "ETAPA2_FFT";

// Buffers de audio y STFT
static int32_t i2s_in_buf[DMA_BLOCK];
static int32_t i2s_out_buf[DMA_BLOCK];

static float stft_ring_buf[N_FFT];      // Buffer deslizante para solapamiento
static float fft_frame_snapshot[N_FFT]; // Copia segura para la tarea de FFT
static float window_coeffs[N_FFT];      // Coeficientes de la ventana
static float fft_complex[N_FFT * 2];    // Arreglo intercalado [Re0, Im0, Re1, Im1...]
static float mag_db[N_FFT / 2];         // Magnitud del espectro (mitad positiva)

// Tablas precalculadas para la FFT Radix-2 nativa (reemplaza a esp-dsp)
static float twiddle_re[N_FFT / 2];
static float twiddle_im[N_FFT / 2];

static SemaphoreHandle_t frame_ready_sem;

// =========================================================
// IMPLEMENTACIÓN NATIVA DE FFT RADIX-2 Y VENTANAS (SIN LIBRERÍAS)
// =========================================================
static void init_fft_tables(void) {
    for (int k = 0; k < N_FFT / 2; k++) {
        float angle = -2.0f * (float)M_PI * (float)k / (float)N_FFT;
        twiddle_re[k] = cosf(angle);
        twiddle_im[k] = sinf(angle);
    }
}

static void fft_radix2_native(float *data, int n) {
    // 1. Permutación Bit-Reversal in-place
    int j = 0;
    for (int i = 0; i < n; i++) {
        if (i < j) {
            float tr = data[2 * i];
            float ti = data[2 * i + 1];
            data[2 * i]     = data[2 * j];
            data[2 * i + 1] = data[2 * j + 1];
            data[2 * j]     = tr;
            data[2 * j + 1] = ti;
        }
        int m = n >> 1;
        while (m >= 1 && j >= m) {
            j -= m;
            m >>= 1;
        }
        j += m;
    }

    // 2. Etapas de mariposas Cooley-Tukey Radix-2
    for (int s = 1; s < n; s <<= 1) {
        int m = s << 1;
        int step = n / m;
        for (int k = 0; k < n; k += m) {
            for (int j_idx = 0; j_idx < s; j_idx++) {
                int tw_idx = j_idx * step;
                float w_r = twiddle_re[tw_idx];
                float w_i = twiddle_im[tw_idx];

                int idx1 = 2 * (k + j_idx);
                int idx2 = 2 * (k + j_idx + s);

                float u_r = data[idx2];
                float u_i = data[idx2 + 1];

                // Multiplicación compleja: t = w * u
                float t_r = w_r * u_r - w_i * u_i;
                float t_i = w_r * u_i + w_i * u_r;

                data[idx2]     = data[idx1]     - t_r;
                data[idx2 + 1] = data[idx1 + 1] - t_i;
                data[idx1]     += t_r;
                data[idx1 + 1] += t_i;
            }
        }
    }
}

static void init_window(int type) {
    if (type == 0) {
        for (int i = 0; i < N_FFT; i++) window_coeffs[i] = 1.0f;
        ESP_LOGI(TAG, "Ventana configurada: RECTANGULAR");
    } else if (type == 1) {
        for (int i = 0; i < N_FFT; i++) {
            window_coeffs[i] = 0.5f * (1.0f - cosf((2.0f * (float)M_PI * i) / (N_FFT - 1)));
        }
        ESP_LOGI(TAG, "Ventana configurada: HANN");
    } else {
        for (int i = 0; i < N_FFT; i++) {
            window_coeffs[i] = 0.54f - 0.46f * cosf((2.0f * (float)M_PI * i) / (N_FFT - 1));
        }
        ESP_LOGI(TAG, "Ventana configurada: HAMMING");
    }
}

static const char* freq_to_note(float freq, int *octave_out) {
    static const char *notes[] = {"Do (C)", "Do# (C#)", "Re (D)", "Re# (D#)", "Mi (E)", "Fa (F)",
                                  "Fa# (F#)", "Sol (G)", "Sol# (G#)", "La (A)", "La# (A#)", "Si (B)"};
    if (freq < 20.0f) { *octave_out = 0; return "Silencio"; }
    int midi = (int)roundf(12.0f * log2f(freq / 440.0f) + 69.0f);
    if (midi < 12 || midi > 127) { *octave_out = 0; return "---"; }
    *octave_out = (midi / 12) - 1;
    return notes[midi % 12];
}

// =========================================================
// TAREA DE ANÁLISIS ESPECTRAL (STFT + FFT + MÉTRICAS)
// =========================================================
static void fft_analysis_task(void *arg) {
    const float delta_f = (float)SAMPLE_RATE / (float)N_FFT;
    int64_t last_fps_time = esp_timer_get_time();
    int frame_count = 0;
    float current_fps = 0.0f;

    while (1) {
        if (xSemaphoreTake(frame_ready_sem, portMAX_DELAY) == pdTRUE) {

            int64_t t_start = esp_timer_get_time();

            // 1. Aplicar ventana y empaquetar en formato complejo
            for (int i = 0; i < N_FFT; i++) {
                fft_complex[2 * i]     = fft_frame_snapshot[i] * window_coeffs[i];
                fft_complex[2 * i + 1] = 0.0f;
            }

            // 2. Ejecutar FFT Radix-2 nativa (sin librerías externas)
            fft_radix2_native(fft_complex, N_FFT);

            // 3. Calcular magnitud espectral y buscar el pico dominante
            int peak_bin = 1;
            float max_mag = 0.0f;

            for (int k = 1; k < N_FFT / 2; k++) {
                float re = fft_complex[2 * k];
                float im = fft_complex[2 * k + 1];
                float mag = sqrtf(re * re + im * im) / (N_FFT / 2);

                mag_db[k] = 20.0f * log10f(mag + 1e-6f);

                if (mag > max_mag) {
                    max_mag = mag;
                    peak_bin = k;
                }
            }

            int64_t t_end = esp_timer_get_time();
            float fft_time_ms = (float)(t_end - t_start) / 1000.0f;

            float f_peak = peak_bin * delta_f;
            int octave = 0;
            const char *note_name = freq_to_note(f_peak, &octave);

            frame_count++;
            int64_t now = esp_timer_get_time();
            if (now - last_fps_time >= 1000000) {
                current_fps = frame_count * 1000000.0f / (float)(now - last_fps_time);
                frame_count = 0;
                last_fps_time = now;
            }

#if SERIAL_MODE == 0
            static int print_div = 0;
            if (++print_div >= 8) {
                printf("Pico: %7.2f Hz (Bin %3d, Mag: %6.1f) | Nota: %-8s Oct %d | Cómputo FFT: %.3f ms | Tasa: %.1f FPS\n",
                       f_peak, peak_bin, max_mag, note_name, octave, fft_time_ms, current_fps);
                print_div = 0;
            }
#else
            printf("CSV,%.3f", mag_db[1]);
            for (int k = 2; k < 128; k++) {
                printf(",%.2f", mag_db[k]);
            }
            printf("\n");
#endif
        }
    }
}

// =========================================================
// PROGRAMA PRINCIPAL Y CAPTURA I2S
// =========================================================
void app_main(void) {
    ESP_LOGI(TAG, "Iniciando Etapa 2: Analizador de Espectro y STFT (FFT Nativa)...");

    init_fft_tables();
    init_window(WINDOW_TYPE);

    frame_ready_sem = xSemaphoreCreateBinary();
    xTaskCreatePinnedToCore(fft_analysis_task, "fft_task", 8192, NULL, 4, NULL, 1);

    i2s_chan_handle_t rx_chan, tx_chan;
    i2s_chan_config_t chan_cfg = I2S_CHANNEL_DEFAULT_CONFIG(I2S_NUM_AUTO, I2S_ROLE_MASTER);
    chan_cfg.dma_desc_num  = 6;
    chan_cfg.dma_frame_num = DMA_BLOCK;
    chan_cfg.auto_clear    = true;
    ESP_ERROR_CHECK(i2s_new_channel(&chan_cfg, &tx_chan, &rx_chan));

    i2s_std_config_t std_cfg = {
        .clk_cfg  = I2S_STD_CLK_DEFAULT_CONFIG(SAMPLE_RATE),
        .slot_cfg = I2S_STD_PHILIPS_SLOT_DEFAULT_CONFIG(I2S_DATA_BIT_WIDTH_32BIT, I2S_SLOT_MODE_MONO),
        .gpio_cfg = {
            .mclk = I2S_GPIO_UNUSED,
            .bclk = I2S_BCLK,
            .ws   = I2S_WS,
            .dout = I2S_DOUT,
            .din  = I2S_DIN,
            .invert_flags = { .mclk_inv = false, .bclk_inv = false, .ws_inv = false },
        },
    };
    std_cfg.slot_cfg.slot_mask = I2S_STD_SLOT_LEFT;

    ESP_ERROR_CHECK(i2s_channel_init_std_mode(tx_chan, &std_cfg));
    ESP_ERROR_CHECK(i2s_channel_init_std_mode(rx_chan, &std_cfg));
    ESP_ERROR_CHECK(i2s_channel_enable(tx_chan));
    ESP_ERROR_CHECK(i2s_channel_enable(rx_chan));

    size_t bytes_read, bytes_written;
    float dc_x1 = 0.0f, dc_y1 = 0.0f;
    int hop_accum = 0;

    while (1) {
        if (i2s_channel_read(rx_chan, i2s_in_buf, sizeof(i2s_in_buf), &bytes_read, portMAX_DELAY) != ESP_OK) {
            continue;
        }
        int n = bytes_read / sizeof(int32_t);

        memmove(stft_ring_buf, &stft_ring_buf[n], (N_FFT - n) * sizeof(float));

        for (int i = 0; i < n; i++) {
            int16_t s16 = (int16_t)(i2s_in_buf[i] >> 16);
            float s = (float)s16;

            float hp = s - dc_x1 + DC_R * dc_y1;
            dc_x1 = s;
            dc_y1 = hp;

            float x = hp * MIC_GAIN;
            stft_ring_buf[N_FFT - n + i] = x;

            if (x >  32767.0f) x =  32767.0f;
            if (x < -32768.0f) x = -32768.0f;
            i2s_out_buf[i] = ((int32_t)((int16_t)x)) << 16;
        }

        i2s_channel_write(tx_chan, i2s_out_buf, n * sizeof(int32_t), &bytes_written, portMAX_DELAY);

        hop_accum += n;
        if (hop_accum >= HOP_SIZE) {
            hop_accum = 0;
            memcpy(fft_frame_snapshot, stft_ring_buf, sizeof(stft_ring_buf));
            xSemaphoreGive(frame_ready_sem);
        }
    }
}