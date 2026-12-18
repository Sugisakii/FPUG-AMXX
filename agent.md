# Agent Guidelines - FPUG-AMXX (Pug Mod)

Este documento define el contexto, arquitectura, rutas de herramientas y reglas de desarrollo para cualquier agente que trabaje en el repositorio **FPUG-AMXX**.

---

## 1. Información General del Proyecto

- **Nombre:** FPUG-AMXX (Pug Mod)
- **Autor Original:** Sugisaki
- **Juego:** Counter-Strike 1.6 (Half-Life / GoldSrc)
- **Lenguaje:** Pawn (AMX Mod X 1.10+)
- **Dependencias Principales:**
  - AMX Mod X 1.10+
  - ReGameDLL_CS
  - ReAPI
  - Fakemeta & Fun

---

## 2. Entorno y Rutas de Herramientas

### Compilador (`amxxpc.exe`)
```
C:\Users\Sugi\Downloads\steamcmd\steamapps\common\Half-Life\cstrike\addons\amxmodx\scripting\amxxpc.exe
```

### Directorio de Includes
```
C:\Users\Sugi\Downloads\steamcmd\steamapps\common\Half-Life\cstrike\addons\amxmodx\scripting\include
```
> **Regla de Oro:** Siempre que se necesite consultar una constante, estructura, hook o nativa de ReAPI (`reapi.inc`, `reapi_gamedll.inc`, `reapi_gamedll_const.inc`, `cssdk_const.inc`, etc.) o de AMX Mod X (`amxmodx.inc`, `cellarray.inc`, `celltrie.inc`), se deben leer los archivos `.inc` directamente desde este directorio.

### Directorio de Salida de Plugins Compilados (`.amxx`)
```
C:\Users\Sugi\Downloads\steamcmd\steamapps\common\Half-Life\cstrike\addons\amxmodx\plugins\
```

### Comando de Compilación (PowerShell)
Para compilar el Core y el Subplugin de Extras enviando los binarios directamente a la carpeta de plugins del servidor:
```powershell
# Compilar Core (pug_mod.sma)
& "C:\Users\Sugi\Downloads\steamcmd\steamapps\common\Half-Life\cstrike\addons\amxmodx\scripting\amxxpc.exe" "c:\Users\Sugi\Documents\Github\FPUG-AMXX\pug_mod.sma" -i"C:\Users\Sugi\Downloads\steamcmd\steamapps\common\Half-Life\cstrike\addons\amxmodx\scripting\include" -i"c:\Users\Sugi\Documents\Github\FPUG-AMXX" -o"C:\Users\Sugi\Downloads\steamcmd\steamapps\common\Half-Life\cstrike\addons\amxmodx\plugins\pug_mod.amxx"

# Compilar Subplugin de Extras (pug_extras.sma)
& "C:\Users\Sugi\Downloads\steamcmd\steamapps\common\Half-Life\cstrike\addons\amxmodx\scripting\amxxpc.exe" "c:\Users\Sugi\Documents\Github\FPUG-AMXX\pug_extras.sma" -i"C:\Users\Sugi\Downloads\steamcmd\steamapps\common\Half-Life\cstrike\addons\amxmodx\scripting\include" -i"c:\Users\Sugi\Documents\Github\FPUG-AMXX" -o"C:\Users\Sugi\Downloads\steamcmd\steamapps\common\Half-Life\cstrike\addons\amxmodx\plugins\pug_extras.amxx"
```
> **Nota:** Al usar el parámetro `-o`, el binario compilado se genera directamente en la carpeta de plugins del servidor, manteniendo el workspace de Git limpio sin archivos `.amxx` sin seguimiento.

---

## 3. Estructura del Proyecto

- **`pug_mod.sma`**: Plugin núcleo del sistema PUG. Contiene la máquina de estados, hooks de rondas, C4, daño, votaciones, scoreboard y comandos base.
- **`pug.inc`**: Include público con enumeraciones (`PUG_STATE`, `PUG_EVENTS`, `PUG_STATE_FLAG`) y nativas (`PugRegisterCommand`, `PugRegisterVote`, `register_pug_event`, `PugCommence`, `PugSwapTeams`, `PugFreezePlayers`, `PugSetScoreboard`, etc.) para creación de submódulos o addons.
- **`pug_extras.sma`**: Subplugin modular oficial que implementa Ronda de Cuchillo, Elección de Bando (`.stay` / `.swap`), Pausa Táctica (`.pause` / `.unpause`) y comandos `.hp` / `.score` usando exclusivamente la API de `pug.inc` y ReAPI.
- **`README.md`**: Documentación de CVARS, comandos de chat y descripción para usuarios.

---

## 4. Arquitectura y Máquina de Estados

### Estados del PUG (`PUG_STATE`)
1. **`NO_ALIVE` (0):** Modo Warmup / Calentamiento. Ronda infinita, dinero al máximo, reaparición inmediata. Los jugadores usan `.ready` / `.unready` mientras el HUD muestra el recuento de jugadores listos.
2. **`VOTING` (1):** Estado de votaciones. Comienza con la votación de mapas (`StartVoteMap`) si está activa, seguida por cualquier votación global registrada por addons (`g_aRegisterVotes`).
3. **`STAGE_EXTRA` (2):** Fase controlada por un subplugin externo tras `PUG_VOTING_END` (por ejemplo, Ronda de Cuchillo y Votación de Bando) antes de iniciar el conteo de `COMMENCING`.
4. **`COMMENCING` (3):** Conteo regresivo previo al inicio formal (5 segundos). Inmovilización con `FL_FROZEN`, reseteo completo y preparación para la primera ronda competitiva.
5. **`ALIVE` (4):** Partido en juego. Aplicación de `cvar_pug`, conteo de rondas ganadas por CT / TT, control de medio tiempo (`is_intermission`), swap de equipos sin perder frags, prórrogas (`overtime`), y registro de daño de ronda (`g_iDamage`).
6. **`ENDING` (5):** Fin del encuentro tras cumplir las condiciones de victoria o empate. Muestra resultado en el scoreboard durante el descanso final y reinicia a `StartPregame`.

### Sistema de Eventos (`PUG_EVENTS`)
Los addons pueden suscribirse mediante `register_pug_event(event, "MyCallback")`:
- `PUG_START`
- `ALL_PLAYER_IS_READY`
- `PUG_VOTING_END` (retornar `PLUGIN_HANDLED` detiene el paso automático a `COMMENCING` hasta llamar a `PugCommence()`)
- `ROUND_START`
- `ROUND_END` (recibe `TeamName:win_team`)
- `PUG_END` (recibe `TeamName:win_team`)
- `INTERMISSION_START`
- `INTERMISSION_END`

### Comandos say (`PugRegisterCommand`)
- Registrados en el Trie `g_commands`.
- Soportan verificación de flags de privilegios de admin y máscaras de estado (`PUG_STATE_FLAG`) para controlar cuándo pueden ejecutarse.

---

## 5. Reglas y Buenas Prácticas de Desarrollo

1. **ReAPI First:** Priorizar funciones y hooks de ReAPI (`RegisterHookChain`, `rg_*`, `get_member`, `set_member`, `get_member_game`, `set_member_game`) sobre módulos legacy de AMXX siempre que sea posible para máxima eficiencia.
2. **Chequeo de Índices y Conexión:**
   - Jugadores válidos en rango `1 <= id <= g_iMaxPlayers` y comprobación con `is_user_connected(id)` o `is_user_alive(id)`.
3. **Manejo de Cadenas y Arrays:**
   - Usar `charsmax()` en todos los buffers de texto.
   - Formatear con `formatex()` o `fmt()` en lugar de `format()` cuando no hay solapamiento.
   - Liberar o limpiar siempre estructuras dinámicas (`ArrayDestroy`, `TrieDestroy`, `TrieClear`).
4. **Bitmasks y Sincronización:**
   - Emplear macros de bits (`SetReadyBit`, `ClearReadyBit`, `IsReadyBit`) para flags booleanos por jugador de forma ligera.
5. **Verificación Obligatoria de Compilación:**
   - Tras cualquier edición, compilar usando el script/comando indicado y verificar **0 errores y 0 warnings**.
