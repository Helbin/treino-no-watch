# SportOS Training

App de iPhone que envia treinos (planilha, calendário, Claude) ao app Exercício do Apple Watch via WorkoutKit, com alertas de ritmo. Servidor em Cloudflare Workers + D1 (contas, professor/aluno, painel web, conector MCP do Claude).

- `Treino Watch.xcodeproj` / `Treino Watch/` — app iOS (SwiftUI, iOS 18+).
- `server/` — servidor (`node build.mjs` gera `dist/worker.js`; detalhes em `server/LEIA-ME.md`).
- `CLAUDE.md` — decisões e mapa do projeto.
- `PUBLICAR-TESTFLIGHT-FABIO.md` — publicação no TestFlight.

Publicação: cada push na `main` gera uma versão no TestFlight pelo Xcode Cloud (configurado na conta do Fábio).
