
puerto = "COM5"; 
baudrate = 115200;

try
    s = serialport(puerto, baudrate);
    configureTerminator(s, "LF");
catch ME
    disp('Error al conectar. Asegúrate de que el monitor serie del ESP32 esté CERRADO.');
    rethrow(ME);
end


Fs = 16000;
N_FFT = 1024;
num_bins = 127; 
resolucion_hz = Fs / N_FFT;
frecuencias = (1:num_bins) * resolucion_hz;


figure('Name', 'Analizador de Espectro I2S', 'NumberTitle', 'off');
hPlot = plot(frecuencias, zeros(1, num_bins), 'b', 'LineWidth', 1.5);
xlabel('Frecuencia (Hz)');
ylabel('Magnitud (dB)');
title('Análisis Espectral en Tiempo Real (ESP32-S3)');
grid on;
ylim([-20 90]); 
xlim([0 frecuencias(end)]);


flush(s);
disp('Capturando datos... Cierra la ventana del gráfico para detener.');


while isgraphics(hPlot)
    try
       
        str = readline(s);

        
        if startsWith(str, "CSV,")
            datos_str = split(str, ',');

           
            if length(datos_str) == (num_bins + 1)
                magnitudes = str2double(datos_str(2:end));

                
                hPlot.YData = magnitudes;
                drawnow limitrate;
            end
        end
    catch
        
        continue;
    end
end


clear s;
disp('Puerto serie liberado.');
