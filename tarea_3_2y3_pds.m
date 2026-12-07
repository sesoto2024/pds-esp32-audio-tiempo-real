% =========================================================
% ETAPA 3 (TAREAS 2 Y 3): VALIDACIÓN FIR vs IIR EN MATLAB
% =========================================================
Fs = 16000;
fc = 1000;
M  = 64; % Orden del FIR (65 taps)

% --- 1. DISEÑO FIR (Ventana Hamming) ---
n = 0:M;
wc = 2 * pi * (fc / Fs);
m = n - M/2;
h_ideal = sin(wc * m) ./ (pi * m);
h_ideal(m == 0) = wc / pi;
w_hamm = 0.54 - 0.46 * cos(2 * pi * n / M);
h_fir = h_ideal .* w_hamm;
h_fir = h_fir / sum(h_fir); % Normalización ganancia DC = 1

% --- 2. DISEÑO IIR (Butterworth Orden 4 - Bilineal en 2 SOS) ---
K = tan(pi * fc / Fs);
K2 = K^2;
d = [2*cos(3*pi/8), 2*cos(pi/8)];

b_iir = 1; a_iir = 1;
for s = 1:2
    norm = 1 / (1 + d(s)*K + K2);
    bs = [K2*norm, 2*K2*norm, K2*norm];
    as = [1, 2*(K2 - 1)*norm, (1 - d(s)*K + K2)*norm];
    b_iir = conv(b_iir, bs);
    a_iir = conv(a_iir, as);
end

% --- 3. RESPUESTA EN FRECUENCIA H(e^jw) ---
f = linspace(0, Fs/2, 2048);
z = exp(1j * 2 * pi * f / Fs);
H_fir = polyval(h_fir, z.^-1);
H_iir = polyval(b_iir, z.^-1) ./ polyval(a_iir, z.^-1);

% --- 4. POLOS, CEROS Y ESTABILIDAD DEL IIR ---
ceros_iir = roots(b_iir);
polos_iir = roots(a_iir);
fprintf('Magnitud máxima de polos IIR: %.4f (< 1 => ESTABLE)\n', max(abs(polos_iir)));
fprintf('Atenuación teórica a 2500 Hz -> FIR: %.1f dB | IIR: %.1f dB\n', ...
    20*log10(abs(H_fir(find(f>=2500,1)))), 20*log10(abs(H_iir(find(f>=2500,1)))));

% --- 5. GRÁFICOS PARA EL INFORME ---
figure('Name', 'Etapa 3: Tareas 2 y 3', 'Color', 'w', 'Position', [100 100 1000 700]);

% Magnitud |H(f)|
subplot(2,2,[1 2]);
plot(f, 20*log10(abs(H_fir) + 1e-12), 'b', 'LineWidth', 1.8, 'DisplayName', 'FIR Orden 64 (Hamming)');
hold on; grid on;
plot(f, 20*log10(abs(H_iir) + 1e-12), 'r--', 'LineWidth', 1.8, 'DisplayName', 'IIR Butterworth Orden 4');
xline(fc, 'k:', 'LineWidth', 1.2, 'DisplayName', 'f_c = 1000 Hz');
ylim([-80 5]); xlim([0 5000]);
title('Respuesta en Magnitud |H(f)|'); xlabel('Frecuencia (Hz)'); ylabel('Magnitud (dB)');
legend('Location', 'northeast');

% Fase (Verificación fase lineal FIR vs no lineal IIR)
subplot(2,2,3);
plot(f, unwrap(angle(H_fir)), 'b', 'LineWidth', 1.5, 'DisplayName', 'FIR (Fase Lineal)');
hold on; grid on;
plot(f, unwrap(angle(H_iir)), 'r--', 'LineWidth', 1.5, 'DisplayName', 'IIR (Fase No Lineal)');
xlim([0 1500]);
title('Respuesta de Fase (Banda de Paso)'); xlabel('Frecuencia (Hz)'); ylabel('Fase (rad)');
legend('Location', 'southwest');

% Diagrama de Polos y Ceros IIR
subplot(2,2,4);
th = linspace(0, 2*pi, 200);
plot(cos(th), sin(th), 'k--'); hold on; grid on; axis equal;
plot(real(ceros_iir), imag(ceros_iir), 'bo', 'MarkerSize', 8, 'LineWidth', 1.5, 'DisplayName', 'Ceros');
plot(real(polos_iir), imag(polos_iir), 'rx', 'MarkerSize', 10, 'LineWidth', 2, 'DisplayName', 'Polos');
title('Diagrama de Polos y Ceros (IIR Orden 4)'); xlabel('Real'); ylabel('Imaginario');
legend('Location', 'best');