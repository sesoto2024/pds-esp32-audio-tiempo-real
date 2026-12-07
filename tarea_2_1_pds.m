port = "COM5";      
baudRate = 115200;

Fs = 16000;
N = 1024;
numBins = 127;     
delta_f = Fs / N;


f_axis = (1:numBins) * delta_f; 

try
    s = serialport(port, baudRate);
    configureTerminator(s, "LF");
    disp("Capturando FFT de la placa... Mantén el tono sonando.");

    real_mag_db = zeros(1, numBins);

    for i = 1:15
        raw_line = readline(s);
        if startsWith(raw_line, "CSV,")
            data_str = split(raw_line, ',');
            if length(data_str) - 1 == numBins
                real_mag_db = str2double(data_str(2:end))';
            end
        end
    end
    clear s; 
    disp("Captura exitosa.");
catch
    error("Error abriendo puerto. Asegúrate de cerrar VS Code y revisar el COM.");
end


f_test = 440; 
t = (0:N-1) / Fs;
x_ideal = sin(2 * pi * f_test * t);


win_hann = 0.5 * (1 - cos(2 * pi * (0:N-1) / (N-1)));
X_ideal = fft(x_ideal .* win_hann, N);


mag_ideal = abs(X_ideal) / (N/2);
theo_mag_db = 20 * log10(mag_ideal + 1e-12);
theo_mag_db_cut = theo_mag_db(2:numBins+1);



theo_mag_db_norm = theo_mag_db_cut - max(theo_mag_db_cut);
real_mag_db_norm = real_mag_db - max(real_mag_db);


figure('Name', 'Tarea 1: Validación FFT Normalizada', 'Color', 'w', 'Position', [100, 100, 800, 500]);

plot(f_axis, theo_mag_db_norm, 'b', 'LineWidth', 2.5, 'DisplayName', 'Modelo Teórico (MATLAB)');
hold on;
grid on;

plot(f_axis, real_mag_db_norm, 'r', 'LineWidth', 2, 'DisplayName', 'Hardware Real (ESP32-S3 + INMP441)');

xlim([0 1000]); 
ylim([-100 10]); 
title(sprintf('Tarea 1: Comparación FFT Normalizada a 0 dBFS (Tono %d Hz)', f_test));
xlabel('Frecuencia (Hz)');
ylabel('Magnitud Relativa (dBFS)');
legend('Location', 'northeast', 'FontSize', 11);


[max_mag_norm, max_idx] = max(real_mag_db_norm);
peak_f = f_axis(max_idx);
plot(peak_f, max_mag_norm, 'ko', 'MarkerSize', 8, 'LineWidth', 2, 'HandleVisibility', 'off');
text(peak_f + 15, max_mag_norm, sprintf('Pico Real: %.1f Hz', peak_f), ...
    'Color', 'black', 'FontWeight', 'bold', 'VerticalAlignment', 'bottom');
