# Prototipo: Mod 2v1 Local (2 Humanos vs 1 IA)

## Objetivo
Criar um mod que combine **MultiHustle** (3 players) + **AIController** (IA) para permitir 2 jogadores humanos lutarem contra uma IA controlada pelo mod.

## Decisões
- **Multiplayer base**: usar MultiHustle (já suporta 3+ players em singleplayer)
- **IA**: adaptar `AIController.gd` existente para ignorar players humanos
- **Scope**: local/couch co-op only (online não está pronto)
- **Complexidade**: ~20-30 linhas de mudança no AIController

## Próximas Ações
1. [ ] Instalar/baixar MultiHustle do Steam Workshop
2. [ ] Testar MultiHustle com 3 players localmente (sem IA ainda)
3. [ ] Adaptar `AIController.gd`:
   - Detectar quantos players são humanos
   - IA só toma decisões pro player IA (ignorar inputs humanos)
   - Garantir que input local é respeitado
4. [ ] Testar 2v1: 2 humanos vs IA

## Notas Técnicas
- `AIController.gd` já navega `game.players.values()` genericamente
- Chave será distinguir players humanos (local input ou `Network.multiplayer_active`) vs IA
- MultiHustle pode ser sensível a core updates do jogo

## Referências
- [MultiHustle Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=2974289284)
- `EnemyAI/AIController.gd` — lógica da IA a adaptar
