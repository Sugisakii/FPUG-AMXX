#if defined _pug_include
	#endinput
#endif
#define _pug_include

#include <reapi>

enum PUG_STATE
{
	NO_ALIVE = 0,
	VOTING,
	STAGE_EXTRA,
	COMMENCING,
	ALIVE,
	ENDING
}

const PUG_STATE_FLAG:FLAG_NO_ALIVE    = any:(1 << any:NO_ALIVE)
const PUG_STATE_FLAG:FLAG_VOTING      = any:(1 << any:VOTING)
const PUG_STATE_FLAG:FLAG_STAGE_EXTRA = any:(1 << any:STAGE_EXTRA)
const PUG_STATE_FLAG:FLAG_COMMENCING  = any:(1 << any:COMMENCING)
const PUG_STATE_FLAG:FLAG_ALIVE       = any:(1 << any:ALIVE)
const PUG_STATE_FLAG:FLAG_ENDING      = any:(1 << any:ENDING)
const PUG_STATE_FLAG:FLAG_ALL         = any:(FLAG_NO_ALIVE | FLAG_VOTING | FLAG_STAGE_EXTRA | FLAG_COMMENCING | FLAG_ALIVE | FLAG_ENDING)

enum PUG_EVENTS
{
	PUG_START = 0,          /* (void) */
	ALL_PLAYER_IS_READY,    /* (void) */
	PUG_VOTING_END,         /* (void) - Retornar PLUGIN_HANDLED detiene el inicio automatico hacia COMMENCING */
	ROUND_START,            /* (void) */
	ROUND_END,              /* (TeamName:win_team) */
	PUG_END,                /* (TeamName:win_team) */
	INTERMISSION_START,     /* (void) */
	INTERMISSION_END        /* (void) */
}

/**
 * Registra un comando de chat con prefijo '.' (ej. ".ready").
 *
 * @param name          Nombre del comando sin el punto inicial.
 * @param fwd           Funcion callback: public fwd(id, const args[])
 * @param flags         Flags de acceso de admin (-1 para cualquiera).
 * @param stateflag     Mascara de estados permitidos (PUG_STATE_FLAG).
 */
native PugRegisterCommand(const name[], const fwd[], flags = -1, PUG_STATE_FLAG:stateflag = FLAG_NO_ALIVE);

/**
 * Avanza a la siguiente votacion registrada en la cola.
 */
native PugNextVote();

/**
 * Registra una nueva votacion global en la fase VOTING.
 *
 * @param name          Titulo del menu de votacion.
 * @param function      Callback al finalizar: public function(win_option)
 */
native PugRegisterVote(const name[], const function[]);

/**
 * Agrega una opcion a la ultima votacion registrada con PugRegisterVote.
 *
 * @param option        Texto de la opcion.
 */
native PugRegisterVoteOption(const option[]);

/**
 * Inicia la fase de votaciones (VOTING).
 */
native PugStart();

/**
 * Inicia formalmente el conteo regresivo del partido (COMMENCING -> ALIVE).
 * Util para subplugins que interceptaron PUG_VOTING_END en STAGE_EXTRA.
 */
native PugCommence();

/**
 * Cancela la partida actual y regresa al calentamiento (NO_ALIVE).
 */
native PugCancel();

/**
 * Registra un hook para un evento del ciclo de vida del PUG.
 *
 * @param event         Evento de PUG_EVENTS.
 * @param function      Funcion callback a invocar.
 */
native register_pug_event(PUG_EVENTS:event, const function[]);

/**
 * Obtiene el estado actual del PUG.
 *
 * @return              Valor de PUG_STATE.
 */
native PUG_STATE:pug_get_state();

/**
 * Cambia el estado actual del PUG.
 *
 * @param new_state     Nuevo estado PUG_STATE.
 */
native pug_set_state(PUG_STATE:new_state);

/**
 * Imprime un mensaje formateado en el chat con el prefijo del PUG.
 *
 * @param player        Indice del jugador (0 para todos).
 * @param msg           Cadena de formato.
 */
native PugPrintChat(player, const msg[], any:...);

/**
 * Intercambia los equipos (CT <-> TT) manteniendo puntuaciones y corrigiendo armas/C4.
 */
native PugSwapTeams();

/**
 * Actualiza el texto mostrado en el encabezado del Scoreboard (ServerName).
 * Pasar "" restaura el hostname original o el estado por defecto del PUG.
 *
 * @param fmt           Cadena de formato.
 */
native PugSetScoreboard(const fmt[], any:...);

/**
 * Congela o descongela a todos los jugadores conectados usando ReAPI (FL_FROZEN).
 *
 * @param freeze        true para congelar, false para descongelar.
 * @param show_scores   true para mostrar el scoreboard mientras estan congelados.
 */
native PugFreezePlayers(bool:freeze, bool:show_scores = false);

/**
 * Obtiene el numero de ronda actual del PUG.
 */
native pug_get_rounds();

/**
 * Obtiene las rondas ganadas por un equipo (TEAM_CT o TEAM_TERRORIST).
 */
native pug_get_team_score(TeamName:team);
