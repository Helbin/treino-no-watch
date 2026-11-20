# Revisão da Apple: segundo plano, permissões e privacidade

Escrito em 15/11/2026 para o envio da versão com a gravação pelo iPhone, a Equipe e o cartão de compartilhar. Serve para
o TestFlight externo (Beta App Review) e para a App Store. Quem envia é o Fábio (conta Individual), então ele cola os
textos abaixo no App Store Connect.

## 1. O que o app declara e por quê

| Declaração (`Treino-Watch-Info.plist`) | Para quê | Quando é usado | Onde no código |
|---|---|---|---|
| `UIBackgroundModes` → `location` | Gravar corrida e caminhada com a tela bloqueada (distância, ritmo, parciais e percurso) | Só entre "Começar" e "Terminar" de uma gravação que a pessoa iniciou; a barra azul do iOS aparece (`showsBackgroundLocationIndicator`) | `RunRecorder.keepRunningInBackground`, desligado em `stopEverything` |
| `UIBackgroundModes` → `audio` | Avisos por voz da corrida guiada (etapa, ritmo fora da faixa, parciais) por cima da música, com a tela bloqueada | Só durante a gravação; sessão `.playback` / `.voicePrompt` com `duckOthers`, desativada ao fim de cada fala | `RunRecorder` (`AVSpeechSynthesizer`) |
| `UIBackgroundModes` → `bluetooth-central` | Frequência cardíaca de cinta ou relógio (perfil padrão `180D`) com a tela bloqueada | Só durante a gravação e se a pessoa ligar o sensor; procura só o serviço `180D` | `HeartRateMonitor` (`stopScan` e desconexão no fim) |
| `UIBackgroundModes` → `fetch` + `BGTaskSchedulerPermittedIdentifiers` | Conferir se o plano mudou (professor, Claude, painel), atualizar o Apple Watch e avisar | Quando o iOS decidir (BGAppRefreshTask) | `BackgroundRefresh` |
| `NSLocationWhenInUseUsageDescription` | Pedido de localização | Na primeira gravação | `RunRecorder` (`requestWhenInUseAuthorization`; o app não pede "Sempre") |
| `NSMotionUsageDescription` | Cadência | Durante a gravação | `CMPedometer` |
| `NSBluetoothAlwaysUsageDescription` | Sensor de frequência cardíaca | Ao ligar o sensor | `HeartRateMonitor` |
| `NSCameraUsageDescription` | Foto para o cartão de compartilhar | Só ao tocar em "Tirar foto" | `CameraPicker` (`ShareCard.swift`) |
| Fotos | Foto para o cartão | `PhotosPicker`, que não pede permissão (o app só recebe a foto escolhida) | `ShareCard.swift` |
| `NSCalendarsFullAccessUsageDescription` | Espelho dos treinos no Calendário | Só se a pessoa ligar em Ajustes → Integrações | `CalendarMirror` |
| HealthKit (`NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription`, nas build settings e no `InfoPlist.xcstrings`) | Ler treinos, FC, sono e medidas; gravar as corridas gravadas pelo iPhone | Depois da explicação do app (`HealthIntroView`) | `HealthStore`, `RunRecorder` |

O app não usa microfone, contatos, rastreamento (ATT) nem localização "Sempre".

## 2. Texto para "Notes" do App Review (colar em inglês)

```
SportOS Training is a running training calendar that sends structured workouts to the Apple Watch Workout app
(WorkoutKit) and, for people without a watch, records runs and walks with the iPhone.

Background modes are used only while the user is recording a run or walk that they started themselves
(tab bar → Record → "Free run" or "Walk", or "Record with iPhone" on a planned workout):
- location: measures distance, pace, splits and the route with the screen locked. The blue location indicator is
  shown, and updates stop when the user taps Finish. The app only asks for "While Using" permission.
- audio: speaks the guided workout cues (step changes, pace out of range, splits) over the user's music with the
  screen locked. The app does not use the microphone.
- bluetooth-central: reads heart rate from a chest strap or watch broadcasting the standard Heart Rate profile
  (0x180D) with the screen locked. Only used when the user turns on the sensor during a recording.
- fetch: background app refresh checks whether the coach changed the plan, updates the Apple Watch schedule and
  posts a local notification.

The route stays on the device and in the Health app; it is never sent to our server. Recorded workouts are saved to
the Health app (HealthKit write).

How to test without going outside: in the iOS Simulator choose Features → Location → City Run, then tap Record →
Free run; lock the screen to hear the voice cues and see the distance increase. On a device, a short walk works.

Sign in: Sign in with Apple works with any Apple ID; no demo account is needed. An account is optional: the
calendar, recording and Health features work without one.

Privacy policy: https://treino-no-watch.helbert-kreitlow.workers.dev/privacidade
```

## 3. Rótulo de privacidade (App Store Connect → App Privacy)

Pela definição da Apple, "coletado" é o que sai do aparelho. Localização, percurso, fotos, câmera e sensores **não**
saem do iPhone, então não entram no rótulo.

| Tipo de dado | Coletado? | Ligado à pessoa? | Uso | Observação |
|---|---|---|---|---|
| Contato: nome e e-mail | Sim, só com conta | Sim | Funcionalidade do app | Login Apple/Google |
| Identificadores: ID do usuário | Sim, só com conta | Sim | Funcionalidade do app | |
| Saúde e condicionamento: saúde | Sim, só com consentimento | Sim | Funcionalidade do app | Resumo do que foi feito, histórico, lesões, medidas (só se a pessoa autorizar professores/Claude) |
| Saúde e condicionamento: condicionamento | Sim, só com conta | Sim | Funcionalidade do app | Calendário de treinos e, com o mural ligado, "treinou hoje" |
| Conteúdo do usuário: outro conteúdo | Sim, só com conta | Sim | Funcionalidade do app | Observações, recados, publicações do mural, nome de grupos |
| Localização | **Não** | | | Fica no iPhone e no app Saúde |
| Fotos ou vídeos | **Não** | | | A foto do cartão fica no iPhone |
| Dados de uso, diagnóstico, compras, publicidade | **Não** | | | O app não tem analytics nem anúncios |

Rastreamento: **não**. Nenhum dado é usado para publicidade nem compartilhado com corretores de dados.

## 4. Política de privacidade

A versão `2026-11-15.2` (servidor v2.11.0) traz o quadro "O que o app usa só no seu iPhone": localização só durante a
gravação, inclusive com a tela bloqueada; sensor de movimento; Bluetooth; áudio sem microfone; app Saúde (ler e
gravar); câmera e fotos (com a busca de rostos feita no aparelho); Calendário do iPhone; atualização em segundo plano.
Também atualiza os caminhos de tela (Você → Ajustes → …).

## 5. Antes de enviar (checklist)

- [x] Servidor v2.11.0 publicado (a política nova precisa estar no ar no link acima). Conferido em 15/11.
- [x] Notas da seção 2 coladas em App Review Information → Notes (pela API, na versão 1.0.1 e na revisão do TestFlight externo, em 15/11).
- [x] Rótulo de privacidade da seção 3 conferido no App Store Connect (15/11): nome, e-mail, ID do usuário, saúde, condicionamento e outro conteúdo do usuário, ligados à pessoa, só para funcionamento do app; sem rastreamento; localização e fotos fora. Publicado em 10/11, segue valendo.
- [x] "Sign-In Required" desmarcado (o app funciona sem conta).
- [x] Capturas de tela atualizadas: 5 por idioma, com a navegação nova, em `docs/app/loja/` e no App Store Connect (15/11).
- [x] `ITSAppUsesNonExemptEncryption = NO` continua no Info.plist.
