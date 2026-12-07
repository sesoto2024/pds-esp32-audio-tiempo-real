% =========================================================
% TABLA COMPARATIVA EN VIVO: FIR-64 vs IIR-B4 (ESP32-S3)
% =========================================================
clear; clc; close all;

port     = "COM3";   % Cambia si tu ESP32 usa otro puerto COM
baudRate = 115200;

Fs        = 16000;
numBins   = 127;
numMeta   = 6;       % f_peak, max_db_x, diff_fir, diff_iir, fir_us, iir_us
fc_hz     = 1000;

FIR_ORDER = 64;      % 65 taps
IIR_ORDER = 4;       % 2 biquads SOS

% Diseño IIR de referencia para calcular retardo de grupo exacto en f_peak
[b_iir, a_iir] = butter(IIR_ORDER, fc_hz / (Fs / 2), 'low');
retardo_fir_ms = ((FIR_ORDER / 2) / Fs) * 1000; % Constante: 32 muestras = 2.00 ms

% ---------------------------------------------------------
% INTERFAZ GRÁFICA (SOLO TABLA EN TIEMPO REAL)
% ---------------------------------------------------------
fig = figure('Name', 'Tabla Comparativa en Vivo: FIR-64 vs IIR-B4 (ESP32-S3)', ...
             'Color', 'w', 'Position', [150, 200, 1020, 320]);

columnas = { ...
    'Parámetro Comparado', ...
    'Señal Entrada (Micrófono)', ...
    'Filtro FIR (Orden 64 / 65 Taps)', ...
    'Filtro IIR (Butterworth Orden 4)' ...
};

datos_init = { ...
    'Orden / Estructura',      'Sin filtrar (Bypass)',     'Orden 64 (65 coeficientes)',     'Orden 4 (2 Biquads SOS)'; ...
    'Frecuencia y Nivel Pico', 'Esperando audio...',       'Atenuación real: -- dB',         'Atenuación real: -- dB'; ...
    'Fase y Retardo de Grupo', 'Referencia temporal',      'Fase Lineal | Fijo: 2.00 ms',    'No Lineal | Actual: -- ms'; ...
    'Carga de Cómputo (CPU)',  'Bloque DMA = 256 muestras','CPU real: -- us / bloque',       'CPU real: -- us / bloque' ...
};

t_ui = uitable(fig, ...
    'Data', datos_init, ...
    'ColumnName', columnas, ...
    'RowName', [], ...
    'Units', 'normalized', ...
    'Position', [0.03, 0.08, 0.94, 0.84], ...
    'FontSize', 12, ...
    'ColumnWidth', {220, 235, 250, 250});

% ---------------------------------------------------------
% LECTURA SERIAL EN TIEMPO REAL
% ---------------------------------------------------------
s = serialport(port, baudRate);
configureTerminator(s, "LF");
flush(s);
cleanupObj = onCleanup(@() delete(s));

disp("Conectado al ESP32-S3. Acerca un tono al micrófono para actualizar la tabla...");

frame_cnt = 0;
while ishandle(fig)
    if s.NumBytesAvailable > 0
        raw_line = readline(s);
        if startsWith(raw_line, "CSV,")
            parts = split(raw_line, ",");
            if numel(parts) - 1 == (numMeta + numBins)
                meta = str2double(parts(2 : 1 + numMeta));
                
                if ~any(isnan(meta))
                    f_peak   = meta(1);
                    in_db    = meta(2) - 90.3;
                    diff_fir = meta(3);
                    diff_iir = meta(4);
                    fir_us   = meta(5);
                    iir_us   = meta(6);
                    
                    frame_cnt = frame_cnt + 1;
                    if mod(frame_cnt, 2) == 0
                        % Retardo de grupo del IIR en la frecuencia detectada
                        gd_iir = grpdelay(b_iir, a_iir, [f_peak, f_peak + 1], Fs);
                        retardo_iir_ms = (gd_iir(1) / Fs) * 1000;
                        
                        % Relación de velocidad real en el ESP32-S3
                        ratio_cpu = fir_us / max(iir_us, 0.1);
                        
                        nueva_tabla = { ...
                            'Orden / Estructura',      'Sin filtrar (Bypass)', ...
                                                       'Orden 64 (65 taps)', ...
                                                       'Orden 4 (2 Biquads SOS)'; ...
                            'Frecuencia y Nivel Pico', sprintf('%.1f Hz  (%.1f dBFS)', f_peak, in_db), ...
                                                       sprintf('Atenuación: %+.1f dB', diff_fir), ...
                                                       sprintf('Atenuación: %+.1f dB', diff_iir); ...
                            'Fase y Retardo de Grupo', 'Referencia temporal', ...
                                                       sprintf('Lineal | Fijo: %.2f ms', retardo_fir_ms), ...
                                                       sprintf('No Lineal | Actual: %.2f ms', retardo_iir_ms); ...
                            'Carga de Cómputo (CPU)',  '256 muestras (16 ms audio)', ...
                                                       sprintf('%.1f us/bloque (%.1fx más lento)', fir_us, ratio_cpu), ...
                                                       sprintf('%.1f us/bloque (Más rápido)', iir_us) ...
                        };
                        set(t_ui, 'Data', nueva_tabla);
                        drawnow limitrate;
                    end
                end
            end
        end
    else
        pause(0.002);
    end
end