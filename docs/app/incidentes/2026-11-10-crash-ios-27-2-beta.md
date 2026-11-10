# Crash ao abrir no iOS 27.2 beta, build 1.0 (2611101820), 10/11/2026

**Sintoma:** o app fechava logo ao abrir (4 crashes entre 16:55 e 16:56) no iPhone 17 Pro Max do Fábio, com **iOS 27.2 beta (24B5089g)**. Foi preciso desinstalar.

**Registro:** `EXC_BAD_ACCESS (KERN_PROTECTION_FAILURE)` no endereço `0x0`, na thread principal. Símbolos traduzidos com o dSYM do envio:
- `PlanStore.statusesForCloud()` (PlanStore.swift:745), a partir de `syncCloud` / `refreshAll` ao abrir;
- `PlanStore.nextWorkout(after:)` (PlanStore.swift:185), a partir de `DayDetail.body` (aba Hoje).

**Causa:** nos dois pontos, a chamada ia para o stub de `static Foundation.Date.>= (Date, Date) -> Bool`, que estava nulo.
- O SDK do iOS 27.2 (Xcode 27.2) traz `Date.>=` e `Date.<=` *back-deployed*: em sistemas antigos o app usa uma cópia embutida; a partir do iOS 27.2, usa o símbolo do sistema (importado como *weak*).
- O beta 24B5089g se declara 27.2, mas ainda não tem esse símbolo. A checagem de versão passa e o app chama o endereço 0.
- Não afeta o iOS 27.2 final nem versões anteriores ao 27.2.

**Correção:**
- `Treino Watch/Compat.swift` define `Date.>=` e `Date.<=` no próprio módulo. Eles têm prioridade sobre os da Foundation e não dependem do sistema.
- Conferido com `xcrun dyld_info -imports`: o binário não importa mais esses símbolos.
- Testado no mesmo iPhone com o calendário de exemplo: abre e funciona sem crash.
- No aparelho, o ideal é também atualizar para o iOS 27.2 final.

**Como investigar o próximo:**
```sh
xcrun devicectl device info files --device <id> --domain-type systemCrashLogs | grep "Treino Watch"
xcrun devicectl device copy from --device <id> --domain-type systemCrashLogs --source "Retired/<arquivo>.ips" --destination crash.ips
# Traduzir endereços: dSYM do arquivo gerado (pasta impressa pelo scripts/enviar-testflight.sh) + atos/lldb
```
