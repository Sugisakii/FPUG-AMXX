#include <amxmodx>
#include <reapi>
#include <pug>

#define PLUGIN  "Pug Extras"
#define VERSION "1.1"
#define AUTHOR  "Sugisaki"

#define TASK_CAPTAIN_PICK   551
#define TASK_PAUSE          552

enum
{
	MODE_NORMAL = 0,
	MODE_CAPTAINS,
	MODE_RANDOM
}

new g_iSelectedMode = MODE_NORMAL
new g_pCaptainPickTime
new g_pPauseMax
new g_pPauseTime

// Manejo de Capitanes y Draft
new g_iCaptains[2] // [0] = Terroristas, [1] = Anti-Terroristas
new g_iCurrentTurn = 0 // 0 = Turno Cap 0 (TT), 1 = Turno Cap 1 (CT)
new Array:g_aAvailablePlayers = Invalid_Array
new g_iPickMenu
new g_iPickCountDown

// Manejo de Pausa Tactica
new bool:g_bInPause = false
new TeamName:g_iPendingPauseTeam = TEAM_UNASSIGNED
new TeamName:g_iActivePauseTeam = TEAM_UNASSIGNED
new g_iTeamPauses[TeamName]
new g_iPauseCountDown

new g_iMaxPlayers
new g_HudSync

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR)

	g_iMaxPlayers        = get_maxplayers()
	g_pCaptainPickTime   = register_cvar("pug_captain_pick_time", "15") // Segundos por turno para elegir
	g_pPauseMax          = register_cvar("pug_pause_max", "1")          // Pausas por equipo por mapa
	g_pPauseTime         = register_cvar("pug_pause_time", "60")        // Duracion de pausa en segundos

	g_HudSync            = CreateHudSyncObj()
	g_aAvailablePlayers  = ArrayCreate(1)

	// Registrar votacion de Modo de Partida
	PugRegisterVote("Modo de Partida", "OnVoteModeDecision")
	PugRegisterVoteOption("Normal")
	PugRegisterVoteOption("Capitan")
	PugRegisterVoteOption("Aleatorio")

	// Registrar eventos del PUG
	register_pug_event(ALL_PLAYER_IS_READY, "OnAllPlayersReady")
	register_pug_event(PUG_VOTING_END, "OnPugVotingEnd")
	register_pug_event(PUG_START, "OnPugStart")
	register_pug_event(ROUND_START, "OnPugRoundStart")
	register_pug_event(ROUND_END, "OnPugRoundEnd")
	register_pug_event(PUG_END, "OnPugEnd")

	// Comandos de Pausa Tactica
	PugRegisterCommand("pause", "CmdPause", -1, FLAG_ALIVE)
	PugRegisterCommand("timeout", "CmdPause", -1, FLAG_ALIVE)
	PugRegisterCommand("unpause", "CmdUnpause", -1, FLAG_ALIVE)

	// Comandos informativos competitivos
	PugRegisterCommand("hp", "CmdHp", -1, FLAG_ALIVE)
	PugRegisterCommand("score", "CmdScore", -1, FLAG_ALIVE)
}

public plugin_end()
{
	if(g_aAvailablePlayers != Invalid_Array)
	{
		ArrayDestroy(g_aAvailablePlayers)
		g_aAvailablePlayers = Invalid_Array
	}
}

public client_disconnected(id)
{
	// Si un jugador o capitan se desconecta durante el draft de capitanes
	if(pug_get_state() == STAGE_EXTRA)
	{
		if(id == g_iCaptains[0] || id == g_iCaptains[1])
		{
			PugPrintChat(0, "^3Un capitan se ha desconectado^1. Cancelando seleccion y volviendo a modo Normal...")
			EndCaptainsDraft(false)
			return
		}

		if(g_aAvailablePlayers != Invalid_Array)
		{
			for(new i = 0 ; i < ArraySize(g_aAvailablePlayers) ; i++)
			{
				if(ArrayGetCell(g_aAvailablePlayers, i) == id)
				{
					ArrayDeleteItem(g_aAvailablePlayers, i)
					break
				}
			}
			if(ArraySize(g_aAvailablePlayers) <= 1)
			{
				FinishRemainingDraft()
			}
		}
	}
}

public OnAllPlayersReady()
{
	ResetExtrasState()
}

public OnPugStart()
{
	g_iTeamPauses[TEAM_TERRORIST] = 0
	g_iTeamPauses[TEAM_CT] = 0
	g_iPendingPauseTeam = TEAM_UNASSIGNED
	g_iActivePauseTeam = TEAM_UNASSIGNED
	g_bInPause = false
}

public OnPugEnd(TeamName:winner)
{
	ResetExtrasState()
}

ResetExtrasState()
{
	g_iSelectedMode = MODE_NORMAL
	g_bInPause = false
	g_iPendingPauseTeam = TEAM_UNASSIGNED
	g_iActivePauseTeam = TEAM_UNASSIGNED

	if(task_exists(TASK_CAPTAIN_PICK))
	{
		remove_task(TASK_CAPTAIN_PICK)
	}
	if(task_exists(TASK_PAUSE))
	{
		remove_task(TASK_PAUSE)
	}
	if(g_iPickMenu)
	{
		menu_destroy(g_iPickMenu)
		g_iPickMenu = 0
	}
	if(g_aAvailablePlayers != Invalid_Array)
	{
		ArrayClear(g_aAvailablePlayers)
	}
}

// =====================================================================
// 1. VOTACION Y MODOS DE PARTIDA (Normal / Capitan / Aleatorio)
// =====================================================================

public OnVoteModeDecision(win_option)
{
	g_iSelectedMode = win_option

	switch(win_option)
	{
		case MODE_NORMAL:
		{
			PugPrintChat(0, "Modo elegido: ^4Normal^1 (se mantienen los equipos actuales).")
		}
		case MODE_CAPTAINS:
		{
			PugPrintChat(0, "Modo elegido: ^4Capitan^1 (seleccion por turnos de jugadores).")
		}
		case MODE_RANDOM:
		{
			PugPrintChat(0, "Modo elegido: ^4Aleatorio^1 (los equipos seran barajeados).")
		}
	}
	PugNextVote()
}

public OnPugVotingEnd()
{
	switch(g_iSelectedMode)
	{
		case MODE_RANDOM:
		{
			ExecuteRandomShuffle()
			return PLUGIN_CONTINUE
		}
		case MODE_CAPTAINS:
		{
			StartCaptainsMode()
			return PLUGIN_HANDLED
		}
	}
	return PLUGIN_CONTINUE
}

// ---------------------------------------------------------------------
// MODO ALEATORIO (Random Shuffle)
// ---------------------------------------------------------------------
ExecuteRandomShuffle()
{
	new players[32], count = 0
	for(new i = 1 ; i <= g_iMaxPlayers ; i++)
	{
		if(!is_user_connected(i))
		{
			continue
		}
		new TeamName:team = get_member(i, m_iTeam)
		if(team == TEAM_TERRORIST || team == TEAM_CT)
		{
			players[count++] = i
		}
	}

	if(count < 2)
	{
		return
	}

	// Barajado Fisher-Yates
	for(new i = count - 1 ; i > 0 ; i--)
	{
		new j = random_num(0, i)
		new temp = players[i]
		players[i] = players[j]
		players[j] = temp
	}

	new half = count / 2
	for(new i = 0 ; i < count ; i++)
	{
		new id = players[i]
		new TeamName:targetTeam = (i < half) ? TEAM_TERRORIST : TEAM_CT
		if(get_member(id, m_iTeam) != targetTeam)
		{
			rg_set_user_team(id, targetTeam)
		}
	}

	PugPrintChat(0, "¡Los equipos han sido ^4barajeados aleatoriamente^1!")
}

// ---------------------------------------------------------------------
// MODO CAPITAN (Draft Interactivo por Turnos)
// ---------------------------------------------------------------------
StartCaptainsMode()
{
	pug_set_state(STAGE_EXTRA)
	PugFreezePlayers(true, false)

	new players[32], count = 0
	for(new i = 1 ; i <= g_iMaxPlayers ; i++)
	{
		if(!is_user_connected(i))
		{
			continue
		}
		new TeamName:team = get_member(i, m_iTeam)
		if(team == TEAM_TERRORIST || team == TEAM_CT)
		{
			players[count++] = i
		}
	}

	if(count < 4)
	{
		PugPrintChat(0, "Jugadores insuficientes para modo Capitan. Continuando en modo Normal...")
		EndCaptainsDraft(false)
		return
	}

	// Seleccionar 2 capitanes al azar
	new c1_idx = random_num(0, count - 1)
	g_iCaptains[0] = players[c1_idx]

	new c2_idx = random_num(0, count - 2)
	if(c2_idx >= c1_idx)
	{
		c2_idx++
	}
	g_iCaptains[1] = players[c2_idx]

	// Asignar Capitán 0 a TT y Capitán 1 a CT
	rg_set_user_team(g_iCaptains[0], TEAM_TERRORIST)
	rg_set_user_team(g_iCaptains[1], TEAM_CT)

	new name1[32], name2[32]
	get_user_name(g_iCaptains[0], name1, charsmax(name1))
	get_user_name(g_iCaptains[1], name2, charsmax(name2))

	PugPrintChat(0, "Capitan Terrorista: ^3%s^1 | Capitan Anti-Terrorista: ^4%s^1", name1, name2)

	// Llenar el pool de jugadores disponibles
	ArrayClear(g_aAvailablePlayers)
	for(new i = 0 ; i < count ; i++)
	{
		new id = players[i]
		if(id != g_iCaptains[0] && id != g_iCaptains[1])
		{
			ArrayPushCell(g_aAvailablePlayers, id)
		}
	}

	g_iCurrentTurn = 0 // Inicia Capitán Terrorista
	StartCaptainTurn()
}

StartCaptainTurn()
{
	if(ArraySize(g_aAvailablePlayers) <= 1)
	{
		FinishRemainingDraft()
		return
	}

	new cap = g_iCaptains[g_iCurrentTurn]
	if(!is_user_connected(cap))
	{
		EndCaptainsDraft(false)
		return
	}

	g_iPickCountDown = get_pcvar_num(g_pCaptainPickTime)

	new name[32]
	get_user_name(cap, name, charsmax(name))
	PugSetScoreboard("Turno: %s (%is)", name, g_iPickCountDown)
	PugPrintChat(0, "Turno de seleccion: ^3%s^1 (%s) - %i segundos.",
		name, g_iCurrentTurn == 0 ? "Terroristas" : "Anti-Terroristas", g_iPickCountDown)

	ShowDraftMenu(cap)

	if(task_exists(TASK_CAPTAIN_PICK))
	{
		remove_task(TASK_CAPTAIN_PICK)
	}
	set_task(1.0, "CaptainPickCountDown", TASK_CAPTAIN_PICK, _, _, "a", g_iPickCountDown)
}

ShowDraftMenu(cap)
{
	if(g_iPickMenu)
	{
		menu_destroy(g_iPickMenu)
		g_iPickMenu = 0
	}

	new title[64]
	formatex(title, charsmax(title), "Elige a tu companero (%is)", g_iPickCountDown)
	g_iPickMenu = menu_create(title, "OnDraftMenuHandler")

	new name[32], id_str[4]
	for(new i = 0 ; i < ArraySize(g_aAvailablePlayers) ; i++)
	{
		new target = ArrayGetCell(g_aAvailablePlayers, i)
		if(is_user_connected(target))
		{
			get_user_name(target, name, charsmax(name))
			num_to_str(target, id_str, charsmax(id_str))
			menu_additem(g_iPickMenu, name, id_str)
		}
	}

	menu_setprop(g_iPickMenu, MPROP_EXIT, MEXIT_NEVER)
	menu_display(cap, g_iPickMenu, 0, g_iPickCountDown)
}

public OnDraftMenuHandler(id, menu, item)
{
	if(item == MENU_EXIT || pug_get_state() != STAGE_EXTRA)
	{
		return
	}

	new cap = g_iCaptains[g_iCurrentTurn]
	if(id != cap)
	{
		return
	}

	new info[4], dummy[2], access, callback
	menu_item_getinfo(menu, item, access, info, charsmax(info), dummy, charsmax(dummy), callback)
	new picked_id = str_to_num(info)

	PickPlayer(picked_id)
}

public CaptainPickCountDown(task)
{
	if(pug_get_state() != STAGE_EXTRA)
	{
		remove_task(task)
		return
	}

	if(--g_iPickCountDown > 0)
	{
		new cap = g_iCaptains[g_iCurrentTurn]
		new name[32]
		get_user_name(cap, name, charsmax(name))
		PugSetScoreboard("Turno: %s (%is)", name, g_iPickCountDown)

		set_hudmessage(0, 255, 0, -1.0, 0.25, 0, 1.0, 1.1)
		ShowSyncHudMsg(0, g_HudSync, "Turno de seleccion: %s (%s)^nTiempo restante: %i seg",
			name, g_iCurrentTurn == 0 ? "Terroristas" : "Anti-Terroristas", g_iPickCountDown)
	}
	else
	{
		// Tiempo agotado: seleccionar primer jugador disponible al azar
		if(ArraySize(g_aAvailablePlayers) > 0)
		{
			new random_idx = random_num(0, ArraySize(g_aAvailablePlayers) - 1)
			new auto_id = ArrayGetCell(g_aAvailablePlayers, random_idx)
			PugPrintChat(0, "^3Tiempo agotado^1. Se ha seleccionado un jugador automaticamente.")
			PickPlayer(auto_id)
		}
		else
		{
			FinishRemainingDraft()
		}
	}
}

PickPlayer(picked_id)
{
	if(task_exists(TASK_CAPTAIN_PICK))
	{
		remove_task(TASK_CAPTAIN_PICK)
	}

	new cap = g_iCaptains[g_iCurrentTurn]
	new TeamName:team = (g_iCurrentTurn == 0) ? TEAM_TERRORIST : TEAM_CT

	if(is_user_connected(picked_id))
	{
		rg_set_user_team(picked_id, team)
		new capName[32], pickedName[32]
		get_user_name(cap, capName, charsmax(capName))
		get_user_name(picked_id, pickedName, charsmax(pickedName))

		PugPrintChat(0, "^3%s^1 eligio a ^4%s^1 para su equipo.", capName, pickedName)
	}

	// Remover del pool de disponibles
	for(new i = 0 ; i < ArraySize(g_aAvailablePlayers) ; i++)
	{
		if(ArrayGetCell(g_aAvailablePlayers, i) == picked_id)
		{
			ArrayDeleteItem(g_aAvailablePlayers, i)
			break
		}
	}

	// Alternar turno al siguiente capitán (0 -> 1 -> 0 ...)
	g_iCurrentTurn = 1 - g_iCurrentTurn
	StartCaptainTurn()
}

FinishRemainingDraft()
{
	// Si queda un último jugador disponible, se auto-asigna al capitán restante
	if(ArraySize(g_aAvailablePlayers) == 1)
	{
		new last_id = ArrayGetCell(g_aAvailablePlayers, 0)
		new TeamName:team = (g_iCurrentTurn == 0) ? TEAM_TERRORIST : TEAM_CT
		if(is_user_connected(last_id))
		{
			rg_set_user_team(last_id, team)
			new lastName[32]
			get_user_name(last_id, lastName, charsmax(lastName))
			PugPrintChat(0, "^4%s^1 se une automaticamente al equipo restante.", lastName)
		}
		ArrayClear(g_aAvailablePlayers)
	}

	PugPrintChat(0, "¡La seleccion de capitanes ha ^4finalizado^1! Comenzando la partida...")
	EndCaptainsDraft(true)
}

EndCaptainsDraft(bool:commence)
{
	if(task_exists(TASK_CAPTAIN_PICK))
	{
		remove_task(TASK_CAPTAIN_PICK)
	}
	if(g_iPickMenu)
	{
		menu_destroy(g_iPickMenu)
		g_iPickMenu = 0
	}
	ArrayClear(g_aAvailablePlayers)

	PugFreezePlayers(false, false)
	PugSetScoreboard("")

	if(commence)
	{
		PugCommence()
	}
	else
	{
		PugCommence()
	}
}

// =====================================================================
// 2. PAUSA TACTICA / TIMEOUT (.pause / .timeout / .unpause)
// =====================================================================

public CmdPause(id)
{
	new TeamName:team = get_member(id, m_iTeam)
	if(team != TEAM_TERRORIST && team != TEAM_CT)
	{
		PugPrintChat(id, "Debes estar en un equipo para solicitar una pausa.")
		return PLUGIN_CONTINUE
	}
	if(g_bInPause)
	{
		PugPrintChat(id, "Ya hay una pausa tactica en curso.")
		return PLUGIN_CONTINUE
	}
	if(g_iPendingPauseTeam != TEAM_UNASSIGNED)
	{
		PugPrintChat(id, "Ya hay una pausa tactica programada para la siguiente ronda.")
		return PLUGIN_CONTINUE
	}

	new max_pauses = get_pcvar_num(g_pPauseMax)
	if(g_iTeamPauses[team] >= max_pauses)
	{
		PugPrintChat(id, "Tu equipo ya agoto sus ^3%i^1 pausas tacticas en esta partida.", max_pauses)
		return PLUGIN_CONTINUE
	}

	g_iPendingPauseTeam = team
	new name[32]
	get_user_name(id, name, charsmax(name))
	PugPrintChat(0, "^3%s^1 solicito una ^4Pausa Tactica^1 para el equipo ^3%s^1 (iniciara en la proxima ronda).",
		name, team == TEAM_CT ? "Anti-Terrorista" : "Terrorista")
	return PLUGIN_CONTINUE
}

public CmdUnpause(id)
{
	if(!g_bInPause)
	{
		PugPrintChat(id, "No hay ninguna pausa tactica activa en este momento.")
		return PLUGIN_CONTINUE
	}
	new TeamName:team = get_member(id, m_iTeam)
	new bool:isAdmin = (get_user_flags(id) & ADMIN_BAN) != 0
	if(team != g_iActivePauseTeam && !isAdmin)
	{
		PugPrintChat(id, "Solo el equipo que solicito la pausa o un Admin puede quitarla.")
		return PLUGIN_CONTINUE
	}

	new name[32]
	get_user_name(id, name, charsmax(name))
	PugPrintChat(0, "^3%s^1 ha reanudado la partida (fin de la Pausa Tactica).", name)
	EndTacticalPause()
	return PLUGIN_CONTINUE
}

public OnPugRoundStart()
{
	if(g_iPendingPauseTeam != TEAM_UNASSIGNED)
	{
		StartTacticalPause(g_iPendingPauseTeam)
		g_iPendingPauseTeam = TEAM_UNASSIGNED
	}
}

public OnPugRoundEnd(TeamName:win_team)
{
	if(g_bInPause)
	{
		EndTacticalPause()
	}
}

StartTacticalPause(TeamName:team)
{
	g_bInPause = true
	g_iActivePauseTeam = team
	g_iTeamPauses[team] += 1
	g_iPauseCountDown = get_pcvar_num(g_pPauseTime)

	PugFreezePlayers(true, false)
	PugPrintChat(0, "^4¡PAUSA TACTICA INICIADA!^1 Equipo: ^3%s^1 (%i segundos). Usa ^4.unpause^1 para reanudar.",
		team == TEAM_CT ? "Anti-Terrorista" : "Terrorista", g_iPauseCountDown)

	UpdatePauseHud()
	set_task(1.0, "PauseCountDownTask", TASK_PAUSE, _, _, "a", g_iPauseCountDown)
}

public PauseCountDownTask(task)
{
	if(!g_bInPause)
	{
		remove_task(task)
		return
	}
	if(--g_iPauseCountDown > 0)
	{
		UpdatePauseHud()
	}
	else
	{
		PugPrintChat(0, "El tiempo de la ^4Pausa Tactica^1 ha finalizado. ¡Continua la partida!")
		EndTacticalPause()
	}
}

UpdatePauseHud()
{
	new min = g_iPauseCountDown / 60
	new sec = g_iPauseCountDown % 60
	PugSetScoreboard("PAUSA %s (%02i:%02i)", g_iActivePauseTeam == TEAM_CT ? "CT" : "TT", min, sec)

	set_hudmessage(255, 170, 0, -1.0, 0.25, 0, 1.0, 1.1)
	ShowSyncHudMsg(0, g_HudSync, "PAUSA TACTICA (%s) - %02i:%02i^nEscribe .unpause para reanudar",
		g_iActivePauseTeam == TEAM_CT ? "Anti-Terroristas" : "Terroristas", min, sec)
}

EndTacticalPause()
{
	g_bInPause = false
	g_iActivePauseTeam = TEAM_UNASSIGNED
	if(task_exists(TASK_PAUSE))
	{
		remove_task(TASK_PAUSE)
	}
	PugFreezePlayers(false, false)
	PugSetScoreboard("")
}

// =====================================================================
// 3. COMANDOS COMPETITIVOS (.hp y .score)
// =====================================================================

public CmdHp(id)
{
	if(is_user_alive(id))
	{
		PugPrintChat(id, "No puedes usar ^3.hp^1 mientras estas vivo.")
		return PLUGIN_CONTINUE
	}

	new TeamName:myTeam = get_member(id, m_iTeam)
	new name[32], count = 0
	for(new i = 1 ; i <= g_iMaxPlayers ; i++)
	{
		if(!is_user_alive(i))
		{
			continue
		}
		new TeamName:otherTeam = get_member(i, m_iTeam)
		if(myTeam == otherTeam && (myTeam == TEAM_CT || myTeam == TEAM_TERRORIST))
		{
			continue
		}
		get_user_name(i, name, charsmax(name))
		new hp = floatround(Float:get_entvar(i, var_health))
		new ap = floatround(Float:get_entvar(i, var_armorvalue))
		client_print_color(id, i, "^4[Pug Mod]^1 ^3%s^1 -> ^4%i HP^1 (%i AP)", name, hp, ap)
		count++
	}

	if(count == 0)
	{
		PugPrintChat(id, "No quedan jugadores enemigos con vida.")
	}
	return PLUGIN_CONTINUE
}

public CmdScore(id)
{
	new rounds = pug_get_rounds()
	new ct_score = pug_get_team_score(TEAM_CT)
	new tt_score = pug_get_team_score(TEAM_TERRORIST)

	PugPrintChat(id, "Marcador (Ronda ^3%i^1) -> ^4Anti-Terroristas: %i^1 | ^3Terroristas: %i^1",
		rounds, ct_score, tt_score)
	return PLUGIN_CONTINUE
}
