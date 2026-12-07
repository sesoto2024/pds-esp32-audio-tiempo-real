% ========================================================
% TAREA 1: VALIDACIÓN COMPARATIVA FFT (MATLAB vs ESP32)
% ========================================================
port = "COM5";       % Asegúrate de que sea el puerto correcto
baudRate = 115200;

Fs = 16000;
N = 1024;
numBins = 127;       % Bins del 1 al 127 que envía el ESP32
delta_f = Fs / N;

% Eje de frecuencias correspondiente a los datos recibidos
f_axis = (1:numBins) * delta_f; 

% ========================================================
% 1. CAPTURA DE DATOS REALES (ESP32-S3)
% ========================================================
try
    s = serialport(port, baudRate);
    configureTerminator(s, "LF");
    disp("Capturando FFT de la placa... Mantén el tono sonando.");

    real_mag_db = zeros(1, numBins);

    % Leemos unas 15 líneas para descartar lecturas a medias y estabilizar
    for i = 1:15
        raw_line = readline(s);
        if startsWith(raw_line, "CSV,")
            data_str = split(raw_line, ',');
            if length(data_str) - 1 == numBins
                real_mag_db = str2double(data_str(2:end))';
            end
        end
    end
    clear s; % Cerramos el puerto inmediatamente
    disp("Captura exitosa.");
catch
    error("Error abriendo puerto. Asegúrate de cerrar VS Code y revisar el COM.");
end

% ========================================================
% 2. CÁLCULO DE LA FFT TEÓRICA (MATLAB)
% ========================================================
f_test = 440; % Tono puro para el modelo
t = (0:N-1) / Fs;
x_ideal = sin(2 * pi * f_test * t);

% Aplicamos la ventana de Hann (Implementación manual sin Toolbox)
win_hann = 0.5 * (1 - cos(2 * pi * (0:N-1) / (N-1)));
X_ideal = fft(x_ideal .* win_hann, N);

% Normalizamos magnitud y pasamos a dB
mag_ideal = abs(X_ideal) / (N/2);
theo_mag_db = 20 * log10(mag_ideal + 1e-12);
theo_mag_db_cut = theo_mag_db(2:numBins+1);

% ========================================================
% 3. NORMALIZACIÓN A 0 dBFS (Igualación de escalas)
% ========================================================
% Fijamos el pico máximo de ambas señales en 0 dB restando su propio máximo
theo_mag_db_norm = theo_mag_db_cut - max(theo_mag_db_cut);
real_mag_db_norm = real_mag_db - max(real_mag_db);

% ========================================================
% 4. GRÁFICA COMPARATIVA PARA EL INFORME
% ========================================================
figure('Name', 'Tarea 1: Validación FFT Normalizada', 'Color', 'w', 'Position', [100, 100, 800, 500]);

% Trazamos la curva teórica normalizada (MATLAB)
plot(f_axis, theo_mag_db_norm, 'b', 'LineWidth', 2.5, 'DisplayName', 'Modelo Teórico (MATLAB)');
hold on;
grid on;

% Trazamos la curva real normalizada (ESP32-S3) encima
plot(f_axis, real_mag_db_norm, 'r', 'LineWidth', 2, 'DisplayName', 'Hardware Real (ESP32-S3 + INMP441)');

xlim([0 1000]); % Hacemos zoom hasta los 1000 Hz
ylim([-100 10]); % El techo ahora es 0 dB
title(sprintf('Tarea 1: Comparación FFT Normalizada a 0 dBFS (Tono %d Hz)', f_test));
xlabel('Frecuencia (Hz)');
ylabel('Magnitud Relativa (dBFS)');
legend('Location', 'northeast', 'FontSize', 11);

% Marcar el pico real
[max_mag_norm, max_idx] = max(real_mag_db_norm);
peak_f = f_axis(max_idx);
plot(peak_f, max_mag_norm, 'ko', 'MarkerSize', 8, 'LineWidth', 2, 'HandleVisibility', 'off');
text(peak_f + 15, max_mag_norm, sprintf('Pico Real: %.1f Hz', peak_f), ...
    'Color', 'black', 'FontWeight', 'bold', 'VerticalAlignment', 'bottom');