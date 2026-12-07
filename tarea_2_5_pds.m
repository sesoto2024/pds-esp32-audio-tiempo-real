
port = "COM5";       
baudRate = 115200;


Fs = 44100;
N_FFT = 1024;
numBins = 511;        
numFrames = 150;      


delta_f = Fs / N_FFT;
f_axis = (1:numBins) * delta_f;


Sxx = zeros(numBins, numFrames) - 40; % Fondo por defecto en -40 dB


try
    
    s = serialport(port, baudRate);
    configureTerminator(s, "LF");
    flush(s);
    disp("Conectado al ESP32 en " + port + ". Esperando datos...");
catch
    error("Error abriendo " + port + ". Asegúrate de cerrar el terminal de VS Code.");
end


fig = figure('Name', 'Espectrograma STFT en Vivo', 'Color', 'w');
ax = axes('Parent', fig);
img = imagesc(ax, 1:numFrames, f_axis, Sxx);

set(ax, 'YDir', 'normal');
colormap(ax, 'hot');      
c = colorbar;
c.Label.String = 'Magnitud (dB)';
caxis([-40 60]);           

xlabel('Tiempo (Frames)');
ylabel('Frecuencia (Hz)');
title('Espectrograma en Tiempo Real (ESP32-S3)');


while isgraphics(fig)
    try
       
        raw_line = readline(s);

       
        if startsWith(raw_line, "CSV,")
            data_str = split(raw_line, ',');

          
            if length(data_str) - 1 == numBins
               
                vals = str2double(data_str(2:end));

             
                Sxx(:, 1:end-1) = Sxx(:, 2:end);


                Sxx(:, end) = vals;

             
                img.CData = Sxx;
                drawnow limitrate;
            end
        end
    catch
        break;
    end
end


clear s;
disp("Conexión con la placa cerrada.");
