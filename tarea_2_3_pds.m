% Configuración del puerto serie
% IMPORTANTE: Cambia "COM3" por el puerto que identificaste en tu PC
puerto = "COM5"; 
baudrate = 115200;

try
    s = serialport(puerto, baudrate);
    configureTerminator(s, "LF");
catch ME
    disp('Error al conectar. Asegúrate de que el monitor serie del ESP32 esté CERRADO.');
    rethrow(ME);
end

% Parámetros extraídos de tu código C
Fs = 16000;
N_FFT = 1024;
num_bins = 127; % El ESP32 envía del bin 1 al 127
resolucion_hz = Fs / N_FFT;
frecuencias = (1:num_bins) * resolucion_hz;

% Configuración de la interfaz gráfica
figure('Name', 'Analizador de Espectro I2S', 'NumberTitle', 'off');
hPlot = plot(frecuencias, zeros(1, num_bins), 'b', 'LineWidth', 1.5);
xlabel('Frecuencia (Hz)');
ylabel('Magnitud (dB)');
title('Análisis Espectral en Tiempo Real (ESP32-S3)');
grid on;
ylim([-20 90]); % Ajusta este rango según la ganancia de tu micrófono
xlim([0 frecuencias(end)]);

% Limpiar buffer para evitar procesar datos viejos
flush(s);
disp('Capturando datos... Cierra la ventana del gráfico para detener.');

% Bucle infinito de lectura y graficado
while isgraphics(hPlot)
    try
        % Leer una línea de texto desde el puerto serie
        str = readline(s);

        % Validar que la trama comience con la cabecera CSV
        if startsWith(str, "CSV,")
            datos_str = split(str, ',');

            % Validar la integridad de los datos (1 texto "CSV" + 127 valores)
            if length(datos_str) == (num_bins + 1)
                magnitudes = str2double(datos_str(2:end));

                % Actualizar los datos Y del gráfico
                hPlot.YData = magnitudes;
                drawnow limitrate;
            end
        end
    catch
        % Ignorar errores de trama incompleta y seguir leyendo
        continue;
    end
end

% Cerrar el puerto al cerrar la ventana
clear s;
disp('Puerto serie liberado.');