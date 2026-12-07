% =======================================================
% CONFIGURACIÓN DEL PUERTO SERIE
% =======================================================
port = "COM5";        % Cambia si tu placa está en otro puerto
baudRate = 115200;

% Parámetros equivalentes a tu ESP32-S3
Fs = 44100;
N_FFT = 1024;
numBins = 511;        % Los 127 bins que envía el C (aprox 0 a 2000 Hz)
numFrames = 150;      % Historial de tiempo (columnas) a mostrar en pantalla

% Eje de frecuencias
delta_f = Fs / N_FFT;
f_axis = (1:numBins) * delta_f;

% Inicializar matriz del espectrograma (Frecuencia x Tiempo)
Sxx = zeros(numBins, numFrames) - 40; % Fondo por defecto en -40 dB

% 1. Abrir conexión con la placa
try
    % En versiones modernas de MATLAB se usa serialport
    s = serialport(port, baudRate);
    configureTerminator(s, "LF");
    flush(s);
    disp("Conectado al ESP32 en " + port + ". Esperando datos...");
catch
    error("Error abriendo " + port + ". Asegúrate de cerrar el terminal de VS Code.");
end

% 2. Configurar la figura y el mapa de calor
fig = figure('Name', 'Espectrograma STFT en Vivo', 'Color', 'w');
ax = axes('Parent', fig);
img = imagesc(ax, 1:numFrames, f_axis, Sxx);

set(ax, 'YDir', 'normal'); % Poner frecuencias bajas (0 Hz) en la parte inferior
colormap(ax, 'hot');       % Mapa de calor (puedes probar 'jet' o 'parula')
c = colorbar;
c.Label.String = 'Magnitud (dB)';
caxis([-40 60]);           % Escala de decibeles (ajustable si ves mucho ruido)

xlabel('Tiempo (Frames)');
ylabel('Frecuencia (Hz)');
title('Espectrograma en Tiempo Real (ESP32-S3)');

% 3. Bucle de lectura y actualización
while isgraphics(fig)
    try
        % Leer una línea del puerto serie
        raw_line = readline(s);

        % Verificar el formato del ESP32
        if startsWith(raw_line, "CSV,")
            data_str = split(raw_line, ',');

            % Validar que llegaron los 127 datos esperados
            if length(data_str) - 1 == numBins
                % Convertir texto a números
                vals = str2double(data_str(2:end));

                % Desplazar el historial gráfico hacia la izquierda
                Sxx(:, 1:end-1) = Sxx(:, 2:end);

                % Insertar la nueva lectura FFT en la última columna
                Sxx(:, end) = vals;

                % Actualizar el gráfico
                img.CData = Sxx;
                drawnow limitrate;
            end
        end
    catch
        break; % Salir si ocurre un error o se cierra la figura
    end
end

% Cerrar el puerto serie al terminar
clear s;
disp("Conexión con la placa cerrada.");