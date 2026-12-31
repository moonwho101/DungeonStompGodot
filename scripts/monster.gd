# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Monster AI, animation and health bar (port of the Monster class in logic.js).
class_name Monster
extends RefCounted

enum State { IDLE, ALERT, CHASE, ATTACK, HURT, DEATH, FLEE }

const MELEE_REACH := 135.0
# Max feet-to-feet height difference for a melee swing; keeps monsters from
# hitting a player standing on a ledge or floor above/below them.
const MELEE_VERTICAL_REACH := 64.0
const GESTURES := ["FLIP", "SALUTE", "TAUNT", "WAVE", "POINT"]
const GESTURE_CHANCE := 0.20

const ANIMS := {
	"STAND": {"name": "STAND", "start": 0, "end": 39, "fps": 9.0, "loop": true},
	"RUN": {"name": "RUN", "start": 40, "end": 45, "fps": 10.0, "loop": true},
	"ATTACK": {"name": "ATTACK", "start": 46, "end": 53, "fps": 10.0, "loop": false},
	"PAIN1": {"name": "PAIN1", "start": 54, "end": 57, "fps": 8.0, "loop": false},
	"PAIN2": {"name": "PAIN2", "start": 58, "end": 61, "fps": 8.0, "loop": false},
	"PAIN3": {"name": "PAIN3", "start": 62, "end": 65, "fps": 8.0, "loop": false},
	"JUMP": {"name": "JUMP", "start": 66, "end": 71, "fps": 10.0, "loop": false},
	"FLIP": {"name": "FLIP", "start": 72, "end": 83, "fps": 10.0, "loop": false},
	"SALUTE": {"name": "SALUTE", "start": 84, "end": 94, "fps": 9.0, "loop": false},
	"TAUNT": {"name": "TAUNT", "start": 95, "end": 111, "fps": 9.0, "loop": false},
	"WAVE": {"name": "WAVE", "start": 112, "end": 122, "fps": 9.0, "loop": false},
	"POINT": {"name": "POINT", "start": 123, "end": 134, "fps": 9.0, "loop": false},
	"DEATH1": {"name": "DEATH1", "start": 178, "end": 183, "fps": 7.0, "loop": false},
	"DEATH2": {"name": "DEATH2", "start": 184, "end": 189, "fps": 7.0, "loop": false},
	"DEATH3": {"name": "DEATH3", "start": 190, "end": 197, "fps": 7.0, "loop": false},
}

const DEFAULT_CONFIG := {
	"moveSpeed": 165.0, "turnRate": 6.0, "aggroRadius": 800.0, "deaggroRadius": 1200.0,
	"attackRange": 85.0, "stopDistance": 85.0, "alertDuration": 0.6, "damage": 10, "maxHealth": 100,
	"painSound": "impact.wav", "deathSound": "die.wav", "weaponSound": "swish4.wav",
	"yellSound": "goblin.wav", "sound": "goblin.wav",
	"canCastSpells": false, "spells": [], "spellLevel": "basic", "spellCooldown": 0.0, "bloodColor": 0x9a0a0a,
}

# Personalities layered on top of a family's config (set by its "personality" key in CONFIGS).
# Stat keys are multipliers; behaviour is keyed off the personality id in the AI below.
const PERSONALITIES := {
	"BRUTE": {"title": "Brute", "color": "#f97316", "health": 1.6, "damage": 1.3, "speed": 0.8, "xp": 1.5,
		"barks": ["SMASH!", "You look breakable.", "Me crush!"]},
	"BERSERKER": {"title": "Berserker", "color": "#ef4444", "health": 0.85, "damage": 1.2, "speed": 1.1, "xp": 1.3,
		"barks": ["BLOOD!", "No mercy!", "RAAAAGH!"]},
	"COWARD": {"title": "Coward", "color": "#a3e635", "health": 0.9, "speed": 1.05, "xp": 0.8,
		"barks": ["Uh oh...", "Not the face!", "W-who goes there?"]},
	"CUNNING": {"title": "Cunning", "color": "#a78bfa", "damage": 1.1, "xp": 1.3,
		"barks": ["Catch me if you can.", "Heh heh heh...", "Too slow!"]},
	"SHOWOFF": {"title": "Show-off", "color": "#facc15", "gesture": 2.5, "xp": 1.2,
		"barks": ["Watch this!", "Behold my moves!", "Am I not magnificent?"]},
	"PACK_LEADER": {"title": "Pack Leader", "color": "#38bdf8", "health": 1.25, "aggro": 1.2, "xp": 1.5,
		"barks": ["To me, brothers!", "Intruder! Get it!", "Surround it!"]},
	"DROWSY": {"title": "Drowsy", "color": "#94a3b8", "speed": 0.85, "aggro": 0.5, "alert": 2.5, "xp": 0.8,
		"barks": ["*yawn*", "Five more minutes...", "Huh? Wha?"]},
	"VIGILANT": {"title": "Vigilant", "color": "#22d3ee", "aggro": 1.5, "alert": 0.3, "xp": 1.1,
		"barks": ["I see you!", "Halt!", "Nobody sneaks past me."]},
}
const COWARD_FLEE_HEALTH := 0.4
const COWARD_FLEE_TIME := 2.5
const BERSERK_HEALTH := 0.5
const RALLY_RADIUS := 1000.0
const BARK_CHANCE := 0.6

const SPEED_MULT := 1.5
const SPELLS := ["MAGIC MISSILE", "FIREBALL", "LIGHTNING"]
const SPELL_RECOVERY_SCALE := {"basic": 1.0, "heavy": 0.5, "savage": 0.125}
const ANIMATION_DISTANCE := 3000.0
const DORMANT_DISTANCE := 3400.0
const HP_BAR_DISTANCE_SQ := 2200.0 * 2200.0

static var CONFIGS := {
	"KNIGHT": {"painSound": "impact2.wav", "deathSound": "knightdeath.wav", "weaponSound": "swish9.wav", "yellSound": "knightyell.wav", "sound": "knightyell.wav", "moveSpeed": 150.0 * SPEED_MULT, "aggroRadius": 850.0, "damage": 15, "maxHealth": 20, "personality": "VIGILANT", "barks": ["Halt!", "Stand and face me!", "The kingdom is defended."]},
	"GOBLIN": {"painSound": "impact.wav", "deathSound": "death3.wav", "weaponSound": "swish4.wav", "yellSound": "goblin.wav", "sound": "goblin.wav", "moveSpeed": 190.0 * SPEED_MULT, "aggroRadius": 750.0, "damage": 6, "maxHealth": 18, "personality": "SHOWOFF", "barks": ["Look at me!", "Tiny, but mighty!", "Run, coward!"]},
	"BAUUL": {"painSound": "baullpain.wav", "deathSound": "baull.wav", "weaponSound": "swish1.wav", "yellSound": "baullspeak.wav", "sound": "baullspeak.wav", "moveSpeed": 140.0 * SPEED_MULT, "aggroRadius": 900.0, "damage": 20, "maxHealth": 25, "canCastSpells": true, "spellLevel": "basic", "spells": SPELLS, "attackRange": 620.0, "stopDistance": 270.0, "spellCooldown": 2.0, "personality": "BRUTE", "barks": ["Bauul!", "Crush you!", "No escape!"]},
	"CORPSE": {"painSound": "impact.wav", "deathSound": "goblindeath.wav", "weaponSound": "swish9.wav", "yellSound": "ghoul.wav", "sound": "ghoul.wav", "moveSpeed": 110.0 * SPEED_MULT, "aggroRadius": 650.0, "damage": 8, "maxHealth": 15, "personality": "DROWSY", "barks": ["So tired...", "*groan*", "Five more minutes..."]},
	"SORCERER": {"painSound": "sorcererpain.wav", "deathSound": "sorcererdie.wav", "weaponSound": "swish7.wav", "yellSound": "sorcererspeak.wav", "sound": "sorcererspeak.wav", "moveSpeed": 160.0 * SPEED_MULT, "aggroRadius": 950.0, "damage": 18, "maxHealth": 20, "canCastSpells": true, "spellLevel": "heavy", "spells": SPELLS, "attackRange": 650.0, "stopDistance": 260.0, "spellCooldown": 1.6, "personality": "CUNNING", "barks": ["Feel the weave!", "A clever foe...", "Magic answers me."]},
	"TENTACLE": {"painSound": "impact3.wav", "deathSound": "Skeleton.wav", "weaponSound": "swish9.wav", "yellSound": "mouther.wav", "sound": "mouther.wav", "moveSpeed": 120.0 * SPEED_MULT, "aggroRadius": 700.0, "damage": 5, "maxHealth": 17, "personality": "BERSERKER", "barks": ["*squelch*", "Reach!", "Struggle less!"]},
	"WRAITH": {"painSound": "wraithpain.wav", "deathSound": "wraithdie.wav", "weaponSound": "swish4.wav", "yellSound": "wraithspeak.wav", "sound": "wraithspeak.wav", "moveSpeed": 180.0 * SPEED_MULT, "aggroRadius": 950.0, "damage": 12, "maxHealth": 28, "canCastSpells": true, "spellLevel": "heavy", "spells": SPELLS, "attackRange": 600.0, "stopDistance": 250.0, "spellCooldown": 1.8, "personality": "CUNNING", "barks": ["Join the shades.", "You have strayed.", "Cold awaits you."]},
	"OGRE": {"painSound": "impact3.wav", "deathSound": "death1.wav", "weaponSound": "swish7.wav", "yellSound": "ogreyell.wav", "sound": "ogreyell.wav", "moveSpeed": 130.0 * SPEED_MULT, "aggroRadius": 800.0, "damage": 25, "maxHealth": 25, "canCastSpells": true, "spellLevel": "basic", "spells": SPELLS, "attackRange": 550.0, "stopDistance": 220.0, "spellCooldown": 2.2, "personality": "BRUTE", "barks": ["SMASH!", "Ogre hungry!", "Me break you!"]},
	"PHANTOM": {"painSound": "impact4.wav", "deathSound": "death2.wav", "weaponSound": "swish7.wav", "yellSound": "phantomyell.wav", "sound": "phantomyell.wav", "moveSpeed": 170.0 * SPEED_MULT, "aggroRadius": 900.0, "damage": 16, "maxHealth": 20, "canCastSpells": true, "spellLevel": "basic", "spells": SPELLS, "attackRange": 600.0, "stopDistance": 250.0, "spellCooldown": 2.0, "personality": "SHOWOFF", "barks": ["Can you see me?", "*echoes*", "I am everywhere!"]},
	"OGRO": {"painSound": "impact3.wav", "deathSound": "death1.wav", "weaponSound": "swish7.wav", "yellSound": "ogre.wav", "sound": "ogre.wav", "moveSpeed": 135.0 * SPEED_MULT, "aggroRadius": 800.0, "damage": 14, "maxHealth": 20, "personality": "BRUTE", "barks": ["Ogro crush!", "Little fighter!", "No run!"]},
	"SKELETON2": {"painSound": "impact4.wav", "deathSound": "Skeleton.wav", "weaponSound": "swish9.wav", "yellSound": "skeletonyell.wav", "sound": "skeletonyell.wav", "moveSpeed": 165.0 * SPEED_MULT, "aggroRadius": 800.0, "damage": 10, "maxHealth": 15, "personality": "PACK_LEADER", "barks": ["Bones remember.", "*rattle*", "To me, the dead!"]},
	"DEMONESS": {"painSound": "impact3.wav", "deathSound": "death4.wav", "weaponSound": "swish7.wav", "yellSound": "demonessyell.wav", "sound": "demonessyell.wav", "moveSpeed": 175.0 * SPEED_MULT, "aggroRadius": 950.0, "damage": 22, "maxHealth": 35, "canCastSpells": true, "spellLevel": "savage", "spells": SPELLS, "attackRange": 680.0, "stopDistance": 280.0, "spellCooldown": 1.6, "personality": "SHOWOFF", "barks": ["Watch me burn!", "You amuse me.", "Kneel before beauty!"]},
	"FAERIE": {"painSound": "faeriepain.wav", "deathSound": "faeriedie.wav", "weaponSound": "swish7.wav", "yellSound": "faeriespeak.wav", "sound": "faeriespeak.wav", "moveSpeed": 185.0 * SPEED_MULT, "aggroRadius": 900.0, "damage": 15, "maxHealth": 30, "canCastSpells": true, "spellLevel": "basic", "spells": SPELLS, "attackRange": 700.0, "stopDistance": 300.0, "spellCooldown": 1.4, "personality": "CUNNING", "barks": ["Follow the lights.", "No one catches faerie!", "A clever little trick."]},
	"SLAVE": {"painSound": "impact5.wav", "deathSound": "Skeleton.wav", "weaponSound": "swish9.wav", "yellSound": "slaveyell.wav", "sound": "slaveyell.wav", "moveSpeed": 140.0 * SPEED_MULT, "aggroRadius": 600.0, "damage": 5, "maxHealth": 5, "personality": "COWARD", "barks": ["Please, no!", "I am forced!", "Don't hurt me!"]},
	"WOLF": {"painSound": "wolfpain.wav", "deathSound": "wolfdie.wav", "weaponSound": "swish4.wav", "yellSound": "wolfhowl.wav", "sound": "wolfhowl.wav", "moveSpeed": 210.0 * SPEED_MULT, "aggroRadius": 850.0, "damage": 12, "maxHealth": 20, "personality": "PACK_LEADER", "barks": ["The pack comes!", "Surround it!", "My territory!"]},
	"INSECT": {"painSound": "impact5.wav", "deathSound": "Skeleton.wav", "weaponSound": "swish9.wav", "yellSound": "insectyell.wav", "sound": "insectyell.wav", "moveSpeed": 195.0 * SPEED_MULT, "aggroRadius": 800.0, "damage": 10, "maxHealth": 20, "personality": "BERSERKER", "barks": ["*click*", "*chitter*", "Swarm!"]},
	"OLUVE": {"painSound": "impact5.wav", "deathSound": "Skeleton.wav", "weaponSound": "swish9.wav", "yellSound": "oluveyell.wav", "sound": "oluveyell.wav", "moveSpeed": 150.0 * SPEED_MULT, "aggroRadius": 700.0, "damage": 6, "maxHealth": 17, "personality": "DROWSY", "barks": ["Hmm?", "*slurp*", "Still waking..."]},
	"MUMMY": {"painSound": "mummypain.wav", "deathSound": "mummydie.wav", "weaponSound": "swish7.wav", "yellSound": "mummyspeak.wav", "sound": "mummyspeak.wav", "moveSpeed": 125.0 * SPEED_MULT, "aggroRadius": 750.0, "damage": 12, "maxHealth": 18, "personality": "CUNNING", "barks": ["Defilers!", "My tomb!", "Dust returns to dust."]},
	"HYDRA": {"painSound": "hydrapain.wav", "deathSound": "hydradie.wav", "weaponSound": "swish1.wav", "yellSound": "hydraspeak.wav", "sound": "hydraspeak.wav", "moveSpeed": 145.0 * SPEED_MULT, "aggroRadius": 850.0, "damage": 16, "maxHealth": 20, "personality": "VIGILANT", "barks": ["All heads awake!", "Three paths, no escape.", "Come closer."]},
	"NECROMANCER": {"painSound": "necropain.wav", "deathSound": "necrodie.wav", "weaponSound": "swish5.wav", "yellSound": "necrospeak.wav", "sound": "necrospeak.wav", "moveSpeed": 160.0 * SPEED_MULT, "aggroRadius": 1000.0, "damage": 24, "maxHealth": 35, "canCastSpells": true, "spellLevel": "savage", "spells": SPELLS, "attackRange": 650.0, "stopDistance": 280.0, "spellCooldown": 1.8, "personality": "PACK_LEADER", "barks": ["Rise!", "Death serves me.", "Join my army!"]},
	"IMP": {"painSound": "imppain.wav", "deathSound": "impdie.wav", "weaponSound": "swish1.wav", "yellSound": "impspeak.wav", "sound": "impspeak.wav", "moveSpeed": 180.0 * SPEED_MULT, "aggroRadius": 800.0, "damage": 10, "maxHealth": 20, "personality": "COWARD", "barks": ["Not so fast!", "Catch me!", "Eek!"]},
	"DEMON": {"painSound": "demonpain.wav", "deathSound": "demondie.wav", "weaponSound": "swish7.wav", "yellSound": "demonspeak.wav", "sound": "demonspeak.wav", "moveSpeed": 165.0 * SPEED_MULT, "aggroRadius": 950.0, "damage": 20, "maxHealth": 25, "personality": "BERSERKER", "barks": ["BURN!", "Your soul is mine!", "RAAAAGH!"]},
	"FULIMO": {"painSound": "fulimopain.wav", "deathSound": "fulimodie.wav", "weaponSound": "swish7.wav", "yellSound": "fulimospeak.wav", "sound": "fulimospeak.wav", "moveSpeed": 170.0 * SPEED_MULT, "aggroRadius": 900.0, "damage": 18, "maxHealth": 25, "canCastSpells": true, "spellLevel": "heavy", "spells": SPELLS, "attackRange": 650.0, "stopDistance": 260.0, "spellCooldown": 1.6, "personality": "SHOWOFF", "barks": ["Behold!", "Watch my magic!", "A grand finale!"]},
	"COBRA": {"painSound": "impact3.wav", "deathSound": "snakedie.wav", "weaponSound": "swish7.wav", "yellSound": "snakehiss.wav", "sound": "snakehiss.wav", "moveSpeed": 190.0 * SPEED_MULT, "aggroRadius": 800.0, "damage": 14, "maxHealth": 30, "personality": "VIGILANT", "barks": ["*hiss*", "So close...", "Venom waits."]},
	"DRAGON": {"painSound": "dragonpain.wav", "deathSound": "dragondeath.wav", "weaponSound": "swish7.wav", "yellSound": "dragonyell.wav", "sound": "dragonyell.wav", "moveSpeed": 160.0 * SPEED_MULT, "aggroRadius": 1000.0, "damage": 28, "maxHealth": 30, "personality": "BRUTE", "barks": ["Feel my flame!", "Trespasser!", "My hoard is mine!"]},
	"CENTAUR": {"painSound": "centaurpain.wav", "deathSound": "centaurdeath.wav", "weaponSound": "swish7.wav", "yellSound": "centauryell.wav", "sound": "centauryell.wav", "moveSpeed": 190.0 * SPEED_MULT, "aggroRadius": 850.0, "damage": 12, "maxHealth": 16, "personality": "VIGILANT", "barks": ["Hold your ground!", "No rider escapes!", "You are surrounded."]},
	"CRAZ": {"painSound": "impact.wav", "deathSound": "death3.wav", "weaponSound": "swish7.wav", "yellSound": "orc.wav", "sound": "orc.wav", "moveSpeed": 175.0 * SPEED_MULT, "aggroRadius": 800.0, "damage": 14, "maxHealth": 20, "personality": "BERSERKER", "barks": ["Madness strikes!", "No mercy!", "RAAAAGH!"]},
	"RIDER": {"painSound": "riderpain.wav", "deathSound": "riderdeath.wav", "weaponSound": "swish7.wav", "yellSound": "rideryell.wav", "sound": "rideryell.wav", "moveSpeed": 180.0 * SPEED_MULT, "aggroRadius": 900.0, "damage": 20, "maxHealth": 26, "personality": "PACK_LEADER", "barks": ["Riders, form up!", "Run them down!", "The trail is ours!"]},
	"OKTA": {"painSound": "oktapain.wav", "deathSound": "oktadeath.wav", "weaponSound": "swish7.wav", "yellSound": "oktayell.wav", "sound": "oktayell.wav", "moveSpeed": 165.0 * SPEED_MULT, "aggroRadius": 850.0, "damage": 16, "maxHealth": 25, "canCastSpells": true, "spellLevel": "basic", "spells": SPELLS, "attackRange": 600.0, "stopDistance": 250.0, "spellCooldown": 1.8, "personality": "CUNNING", "barks": ["Eight arms, no escape.", "Coils close!", "A slippery foe."]},
	"SORB": {"painSound": "impact2.wav", "deathSound": "sorbdie.wav", "weaponSound": "swish7.wav", "yellSound": "sorb.wav", "sound": "sorb.wav", "moveSpeed": 170.0 * SPEED_MULT, "aggroRadius": 950.0, "damage": 22, "maxHealth": 29, "canCastSpells": true, "spellLevel": "basic", "spells": SPELLS, "attackRange": 620.0, "stopDistance": 260.0, "spellCooldown": 1.8, "personality": "SHOWOFF", "barks": ["Sorb sees you!", "Watch closely!", "No one leaves!"]},
	# Lizardman brute of the deepest level: pure melee, green blood, and scales that knit back together
	# (regenPerSec once it has gone regenDelay seconds without being hit).
	"SLITH": {"painSound": "slithpain.wav", "deathSound": "slithdeath.wav", "weaponSound": "slithattack.wav", "yellSound": "slithyell.wav", "sound": "slithyell.wav", "moveSpeed": 180.0 * SPEED_MULT, "aggroRadius": 1000.0, "damage": 26, "maxHealth": 42, "bloodColor": 0x3f9a1c, "regenPerSec": 3.0, "regenDelay": 3.0, 	"personality": "BRUTE",
		"barks": ["Ssssmash!", "Your bonesss will crack!", "Hssss... fresh meat!", "The deep belongsss to Slith!"]},
	"XENOID": {"painSound": "xenoidpain.wav", "deathSound": "xenoiddeath.wav", "weaponSound": "xenoidattack.wav", "yellSound": "xenoidyell.wav", "sound": "xenoidyell.wav", "moveSpeed": 210.0 * SPEED_MULT, "aggroRadius": 1000.0, "damage": 22, "maxHealth": 35, "bloodColor": 0x9cae32, "canCastSpells": true, "spellLevel": "savage", "spells": SPELLS, "attackRange": 680.0, "stopDistance": 280.0, "spellCooldown": 1.8, "personality": "CUNNING",
		"barks": ["*chitter*", "*hiss*", "*shriek*"]},
	"CHICKENMAN": {"painSound": "chickenmanpain.wav", "deathSound": "chickenmandeath.wav", "weaponSound": "chickenmanattack.wav", "yellSound": "chickenmanyell.wav", "sound": "chickenmanyell.wav", "moveSpeed": 110.0 * SPEED_MULT, "aggroRadius": 900.0, "damage": 36, "maxHealth": 38, "stenchColor": 0x8c9d35, "personality": "CUNNING",
		"barks": ["*cluck*", "You smell like dinner!", "The coop is mine!"]},
}

# Order matters for substring matching, so keep the browser's key order.
const CONFIG_ORDER := ["KNIGHT", "GOBLIN", "BAUUL", "CORPSE", "SORCERER", "TENTACLE", "WRAITH", "OGRE", "PHANTOM",
	"OGRO", "SKELETON2", "DEMONESS", "FAERIE", "SLAVE", "WOLF", "INSECT", "OLUVE", "MUMMY", "HYDRA", "NECROMANCER",
	"IMP", "DEMON", "FULIMO", "COBRA", "DRAGON", "CENTAUR", "CRAZ", "RIDER", "OKTA", "SORB", "SLITH", "XENOID", "CHICKENMAN"]

const HEALTH_BAR_SHADER := """
shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, cull_disabled;
instance uniform float pct = 1.0;
instance uniform vec4 fill_color = vec4(0.13, 0.77, 0.37, 1.0);
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
}
float rrect(vec2 p, vec2 pos, vec2 size, float r) {
	r = min(r, min(size.x, size.y) * 0.5);
	vec2 c = pos + size * 0.5;
	vec2 q = abs(p - c) - size * 0.5 + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
vec4 over(vec4 dst, vec3 rgb, float a) {
	float oa = a + dst.a * (1.0 - a);
	if (oa <= 0.0) return vec4(0.0);
	return vec4((rgb * a + dst.rgb * dst.a * (1.0 - a)) / oa, oa);
}
void fragment() {
	vec2 px = UV * vec2(256.0, 64.0);
	vec4 col = vec4(0.0);
	float d = rrect(px, vec2(8.0, 4.0), vec2(240.0, 56.0), 8.0);
	col = over(col, vec3(15.0, 23.0, 42.0) / 255.0, 0.85 * clamp(0.5 - d, 0.0, 1.0));
	col = over(col, vec3(1.0), 0.35 * clamp(1.5 - abs(d), 0.0, 1.0));
	float bar = rrect(px, vec2(18.0, 34.0), vec2(220.0, 16.0), 4.0);
	col = over(col, vec3(30.0, 41.0, 59.0) / 255.0, 0.9 * clamp(0.5 - bar, 0.0, 1.0));
	if (pct > 0.0) {
		float fill = rrect(px, vec2(18.0, 34.0), vec2(220.0 * pct, 16.0), 4.0);
		col = over(col, fill_color.rgb, clamp(0.5 - fill, 0.0, 1.0));
	}
	ALBEDO = col.rgb;
	ALPHA = col.a;
}
"""

static var _bar_material: ShaderMaterial = null
static var _bar_quad: QuadMesh = null
static var _bar_font: SystemFont = null
# Size multiplier for the overhead health bar, name, and HP text (1.0 = default).
static var health_bar_scale := 0.50

var game # Game (untyped to avoid a class cycle)
var model: MD2Model
var mesh: MeshInstance3D
var weapon_model: MD2Model = null
var weapon_mesh: Node3D = null
var config: Dictionary
var name := "MONSTER"
var actor_cell := CollisionWorld.ACTOR_NOT_INDEXED
var position := Vector3.ZERO:
	set(value):
		position = value
		if actor_cell != CollisionWorld.ACTOR_NOT_INDEXED:
			var cell := CollisionWorld.actor_cell(value.x, value.z)
			if cell != actor_cell:
				game.collision.actor_moved(self, actor_cell, cell)
				actor_cell = cell
var velocity := Vector3.ZERO
var is_grounded := false
var rotation_y := 0.0
var state: int = State.IDLE
var dead := false
var dormant := false
var health := 100.0
var state_timer := 0.0
var attack_cooldown := 0.0
var has_dealt_damage := false
var current_anim: Dictionary
var anim_timer := 0.0
var anim_complete := false
var prev_pose: Array = []
var fade_timer := 0.0
var fade_duration := 0.15
var bbox := CollisionWorld.Box.new()
var health_bar_height := 75.0
var noise_timer := 0.0
var gesture_timer := randf() # Stagger the once-per-second rolls across active monsters.
var los_timer := 0.0
var has_los := false
var pending_spell := ""
var is_melee_attack := true
var strafe_dir := 1.0
var strafe_timer := 0.0
var hp_bar: Node3D = null
var _hp_quad: MeshInstance3D
var _hp_name: Label3D
var _hp_text: Label3D
var _hp_trait: Label3D
var scale := 1.0
var personality := ""
var enraged := false
var has_fled := false
var attack_cooldown_scale := 1.0
var regen_delay := 0.0
var stench_timer := 0.0
var _base_config: Dictionary
var _slot_frames := PackedInt32Array([0, 0, 0, 0])
var _slot_weights := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _shown_frames := Vector4(-1, -1, -1, -1)
var _shown_weights := Vector4(-1, -1, -1, -1)
var _weapon_shown_frames := Vector4(-1, -1, -1, -1)
var _weapon_shown_weights := Vector4(-1, -1, -1, -1)
var _bbox_frame := -1
var _bbox_position := Vector3.INF
var _bbox_rotation := INF
var _synced_position := Vector3.INF
var _synced_rotation := INF


static func clear_shared() -> void:
	_bar_material = null
	_bar_quad = null
	_bar_font = null


static func get_config(model_name: String) -> Dictionary:
	var cfg := DEFAULT_CONFIG.duplicate(true)
	if model_name == "":
		return cfg
	var clean := model_name.to_upper().strip_edges()
	var key := ""
	if CONFIGS.has(clean):
		key = clean
	else:
		for k: String in CONFIG_ORDER:
			if clean.contains(k):
				key = k
				break
	if key != "":
		cfg.merge(CONFIGS[key], true)
	return cfg


func _init(p_game, p_model: MD2Model, p_mesh: MeshInstance3D, p_weapon_model: MD2Model, p_weapon_mesh: Node3D,
		p_config: Dictionary, initial_position: Vector3, initial_rotation_y: float, p_scale: float) -> void:
	game = p_game
	model = p_model
	mesh = p_mesh
	weapon_model = p_weapon_model
	weapon_mesh = p_weapon_mesh
	scale = p_scale
	config = p_config
	var depth_power: float = 1.0 + (game.dungeon_depth - 1) * 0.15
	if depth_power > 1.0:
		config.maxHealth = roundi(config.maxHealth * depth_power)
		config.damage = roundi(config.damage * depth_power)
	_base_config = config.duplicate(true)
	name = str(config.get("name", "MONSTER")).to_upper()
	position = initial_position
	rotation_y = initial_rotation_y
	_sync_transforms()
	health = config.maxHealth
	current_anim = ANIMS.STAND
	_update_bounding_box(current_anim.start)
	if not bbox.is_empty():
		health_bar_height = bbox.max.y - position.y + 12.0
	noise_timer = 3.0 + randf() * 8.0
	los_timer = randf() * 0.2
	strafe_dir = 1.0 if randf() < 0.5 else -1.0
	set_animation(ANIMS.STAND, true)
	_update_morph_targets(0.0)
	_create_health_bar()
	set_personality(str(config.get("personality", "")))


func _sync_transforms() -> void:
	if position != _synced_position:
		_synced_position = position
		mesh.position = position
		if weapon_mesh != null:
			weapon_mesh.position = position
	if rotation_y != _synced_rotation:
		_synced_rotation = rotation_y
		mesh.rotation = Vector3(0, rotation_y - PI / 2.0, 0)
		if weapon_mesh != null:
			weapon_mesh.rotation = Vector3(0, rotation_y - PI / 2.0, 0)


# ---------------------------------------------------------------- Personality

## Rebuilds the config from the family stats with the personality applied and refills health.
func set_personality(id: String) -> void:
	personality = id if PERSONALITIES.has(id) else ""
	config = _base_config.duplicate(true)
	enraged = false
	has_fled = false
	attack_cooldown_scale = 1.0
	var p: Dictionary = PERSONALITIES.get(personality, {})
	config.maxHealth = maxi(1, roundi(config.maxHealth * float(p.get("health", 1.0))))
	config.damage = maxi(1, roundi(config.damage * float(p.get("damage", 1.0))))
	config.moveSpeed *= float(p.get("speed", 1.0))
	config.aggroRadius *= float(p.get("aggro", 1.0))
	config.deaggroRadius = maxf(config.deaggroRadius, config.aggroRadius * 1.5)
	config.alertDuration *= float(p.get("alert", 1.0))
	config["gestureChance"] = minf(1.0, GESTURE_CHANCE * float(p.get("gesture", 1.0)))
	config["xpMult"] = float(p.get("xp", 1.0))
	health = config.maxHealth
	if _hp_trait != null:
		_hp_trait.text = str(p.get("title", "")).to_upper()
		_hp_trait.modulate = Color(p.get("color", "#ffffff"))
		_hp_trait.visible = personality != ""
	update_health_bar()


func _bark(lines_key: String = "barks", chance: float = BARK_CHANCE) -> void:
	if personality == "" or randf() >= chance or not game.fx.has_method("create_floating_text"):
		return
	var p: Dictionary = PERSONALITIES[personality]
	var line := lines_key
	if config.get(lines_key) is Array:
		line = config[lines_key].pick_random()
	elif p.has(lines_key):
		line = p[lines_key].pick_random()
	game.fx.create_floating_text(line, position + Vector3(0, health_bar_height, 0), p.color)


## Berserkers fight harder once badly hurt.
func _check_enrage(announce: bool) -> void:
	if personality != "BERSERKER" or enraged or health <= 0.0 or health > config.maxHealth * BERSERK_HEALTH:
		return
	enraged = true
	config.moveSpeed *= 1.35
	config.damage = roundi(config.damage * 1.25)
	attack_cooldown_scale = 0.6
	if announce:
		_bark("ENRAGED!", 1.0)


func _should_flee() -> bool:
	return personality == "COWARD" and not has_fled and health > 0.0 and health <= config.maxHealth * COWARD_FLEE_HEALTH


## Pack leaders wake up nearby idle monsters when they spot the player.
func _rally() -> void:
	for other in game.monsters:
		if other == self or other.dead or other.state != State.IDLE:
			continue
		if other.position.distance_to(position) <= RALLY_RADIUS:
			other.set_state(State.ALERT, true)


# ---------------------------------------------------------------- Health bar

func _create_health_bar() -> void:
	if _bar_material == null:
		_bar_material = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = Materials.instance_shader_code(HEALTH_BAR_SHADER)
		_bar_material.shader = sh
		_bar_quad = QuadMesh.new()
		_bar_quad.size = Vector2(1, 1)
		_bar_font = SystemFont.new()
		_bar_font.font_names = PackedStringArray(["Arial", "Segoe UI", "sans-serif"])
		_bar_font.font_weight = 700
	hp_bar = Node3D.new()
	_hp_quad = MeshInstance3D.new()
	_hp_quad.mesh = _bar_quad
	_hp_quad.material_override = Materials.material_for_instance(_bar_material)
	_hp_quad.scale = Vector3(80 * health_bar_scale, 20 * health_bar_scale, 1)
	_hp_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hp_bar.add_child(_hp_quad)
	_hp_name = _make_label(18, HORIZONTAL_ALIGNMENT_LEFT, Vector2(18 - 128, 32 - 20), Color(1, 1, 1))
	_hp_text = _make_label(16, HORIZONTAL_ALIGNMENT_RIGHT, Vector2(238 - 128, 32 - 20), Effects.canvas_color("#cbd5e1"))
	_hp_trait = _make_label(16, HORIZONTAL_ALIGNMENT_CENTER, Vector2(0, 32 + 10), Color(1, 1, 1))
	_hp_trait.visible = false
	hp_bar.add_child(_hp_name)
	hp_bar.add_child(_hp_text)
	hp_bar.add_child(_hp_trait)
	_hp_name.text = name if name != "" else "MONSTER"
	game.world_root.add_child(hp_bar)
	update_health_bar()


func _make_label(size: int, align: int, offset: Vector2, color: Color) -> Label3D:
	var l := Label3D.new()
	l.font = _bar_font
	l.font_size = size
	l.pixel_size = 80.0 / 256.0 * health_bar_scale
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.offset = offset
	l.modulate = color
	l.outline_size = 0
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.render_priority = 2
	return l


func update_health_bar() -> void:
	if hp_bar == null:
		return
	var max_hp: float = config.maxHealth
	var hp := maxf(0.0, ceilf(health))
	var pct := clampf(health / max_hp, 0.0, 1.0)
	var fill := Color(0x22 / 255.0, 0xc5 / 255.0, 0x5e / 255.0)
	if pct < 0.25:
		fill = Color(0xef / 255.0, 0x44 / 255.0, 0x44 / 255.0)
	elif pct < 0.55:
		fill = Color(0xea / 255.0, 0xb3 / 255.0, 0x08 / 255.0)
	Materials.set_instance_parameter(_hp_quad, "pct", pct)
	Materials.set_instance_parameter(_hp_quad, "fill_color", fill)
	_hp_text.text = "%d / %d" % [int(hp), int(max_hp)]


func free_nodes() -> void:
	if is_instance_valid(mesh):
		mesh.queue_free()
	if weapon_mesh != null and is_instance_valid(weapon_mesh):
		weapon_mesh.queue_free()
	if hp_bar != null and is_instance_valid(hp_bar):
		hp_bar.queue_free()


# ---------------------------------------------------------------- Animation

func set_animation(anim: Dictionary, force_reset: bool = false) -> void:
	if anim.is_empty():
		return
	if current_anim.name == anim.name and not force_reset:
		return
	if not force_reset and not current_anim.is_empty():
		prev_pose = get_current_pose()
		fade_timer = 0.0
	else:
		prev_pose = []
	current_anim = anim
	anim_timer = 0.0
	anim_complete = false


# [frameA, frameB, alpha]
func get_current_pose() -> Array:
	var anim := current_anim
	var total: int = anim.end - anim.start + 1
	var progress: float = anim_timer * anim.fps
	var frame_offset: int
	var next_offset: int
	var alpha: float
	if anim.loop:
		var idx := fmod(progress, total)
		frame_offset = floori(idx)
		next_offset = (frame_offset + 1) % total
		alpha = idx - frame_offset
	else:
		var idx := minf(progress, total - 1)
		frame_offset = floori(idx)
		next_offset = mini(frame_offset + 1, total - 1)
		alpha = idx - frame_offset
	return [anim.start + frame_offset, anim.start + next_offset, alpha]


func _slot_add(count: int, frame: int, weight: float) -> int:
	for k in count:
		if _slot_frames[k] == frame:
			_slot_weights[k] += weight
			return count
	_slot_frames[count] = frame
	_slot_weights[count] = weight
	return count + 1


func _update_morph_targets(delta: float) -> void:
	anim_timer += delta
	var anim := current_anim
	var start: int = anim.start
	var total: int = anim.end - start + 1
	var progress: float = anim_timer * anim.fps
	var frame_offset: int
	var next_offset: int
	if anim.loop:
		progress = fmod(progress, total)
		frame_offset = floori(progress)
		next_offset = (frame_offset + 1) % total
	else:
		if anim_timer >= total / anim.fps:
			anim_complete = true
		progress = minf(progress, total - 1)
		frame_offset = floori(progress)
		next_offset = mini(frame_offset + 1, total - 1)
	var alpha := progress - frame_offset
	var frame := start + frame_offset
	var count: int
	if not prev_pose.is_empty() and fade_timer < fade_duration:
		fade_timer += delta
		var blend := minf(1.0, fade_timer / fade_duration)
		var inv := 1.0 - blend
		count = _slot_add(0, prev_pose[0], (1.0 - prev_pose[2]) * inv)
		count = _slot_add(count, prev_pose[1], prev_pose[2] * inv)
		count = _slot_add(count, frame, (1.0 - alpha) * blend)
		count = _slot_add(count, start + next_offset, alpha * blend)
	else:
		prev_pose = []
		_slot_frames[0] = frame
		_slot_weights[0] = 1.0 - alpha
		count = 1
		if alpha > 1e-4:
			count = _slot_add(1, start + next_offset, alpha)
	_show_pose(count)
	_update_bounding_box(frame)


func _show_pose(count: int) -> void:
	model.pack_pose(_slot_frames, _slot_weights, count, 0.001)
	var frames := model.packed_frames
	var weights := model.packed_weights
	if frames != _shown_frames:
		_shown_frames = frames
		Materials.set_instance_parameter(mesh, &"frames", frames)
	if weights != _shown_weights:
		_shown_weights = weights
		Materials.set_instance_parameter(mesh, &"weights", weights)
	if weapon_model == null or not weapon_mesh is GeometryInstance3D:
		return
	if weapon_model.frame_count != model.frame_count:
		weapon_model.pack_pose(_slot_frames, _slot_weights, count, 0.001)
		frames = weapon_model.packed_frames
		weights = weapon_model.packed_weights
	if frames != _weapon_shown_frames:
		_weapon_shown_frames = frames
		Materials.set_instance_parameter(weapon_mesh, &"frames", frames)
	if weights != _weapon_shown_weights:
		_weapon_shown_weights = weights
		Materials.set_instance_parameter(weapon_mesh, &"weights", weights)


func _update_bounding_box(frame: int) -> void:
	if state == State.DEATH:
		bbox.make_empty()
		return
	if frame == _bbox_frame and position == _bbox_position and rotation_y == _bbox_rotation:
		return
	_bbox_frame = frame
	_bbox_position = position
	_bbox_rotation = rotation_y
	var local := model.frame_aabb(frame)
	var xf := Transform3D(Basis(Vector3.UP, rotation_y - PI / 2.0).scaled(Vector3(scale, scale, scale)), position)
	var world := xf * local
	bbox.min = world.position
	bbox.max = world.end


# ---------------------------------------------------------------- AI

## Families with regenPerSec heal once they have gone regenDelay seconds without taking a hit.
func _tick_regen(dt: float) -> void:
	var rate := float(config.get("regenPerSec", 0.0))
	if rate <= 0.0 or health >= config.maxHealth:
		return
	if regen_delay > 0.0:
		regen_delay -= dt
		return
	var before := ceilf(health)
	health = minf(config.maxHealth, health + rate * dt)
	if ceilf(health) != before:
		update_health_bar()
		game.fx.emit_particle(position.x + (randf() - 0.5) * 30.0, position.y + 20.0 + randf() * 40.0,
			position.z + (randf() - 0.5) * 30.0, 0.0, 50.0, 0.0, config.get("bloodColor", 0x9a0a0a), 8.0, 0.6)


func _play_noise(dist: float) -> void:
	if dist > 1200.0:
		return
	var f: String = config.get("yellSound", "")
	if f == "":
		f = config.get("sound", "goblin.wav")
	game.audio.play_world_sound(f, position, 0.7)


func _tick_ambient_noise(dt: float, dist: float) -> void:
	noise_timer -= dt
	if noise_timer <= 0.0:
		noise_timer = 5.0 + randf() * 10.0
		_play_noise(dist)


func _tick_stench(dt: float, dist_sq: float) -> void:
	if not config.has("stenchColor") or state == State.DEATH or dist_sq > 1200.0 * 1200.0:
		return
	stench_timer -= dt
	if stench_timer <= 0.0:
		stench_timer = 0.6
		game.fx.emit_particle(position.x + randf_range(-20.0, 20.0), position.y + randf_range(0.0, 35.0),
			position.z + randf_range(-20.0, 20.0), randf_range(-5.0, 5.0), 25.0, randf_range(-5.0, 5.0),
			config.stenchColor, 9.0, 0.8)


## Returns true when the monster is using its locomotion animation rather than gesturing.
func _active_animation(locomotion: Dictionary, dt: float, dist: float) -> bool:
	if not current_anim.loop and current_anim.name in GESTURES and not anim_complete:
		return false
	gesture_timer -= dt
	if gesture_timer <= 0.0:
		gesture_timer += 1.0
		if randf() < float(config.get("gestureChance", GESTURE_CHANCE)):
			var gesture: Dictionary = ANIMS[GESTURES.pick_random()]
			if gesture.end < model.frame_count:
				set_animation(gesture, current_anim.name == gesture.name)
				if randf() < 0.5:
					_play_noise(dist)
					noise_timer = randf_range(5.0, 15.0)
				return false
	set_animation(locomotion)
	return true


func _resolve(with_others: bool, player_pos: Vector3) -> void:
	var cw: CollisionWorld = game.collision
	is_grounded = cw.resolve_capsule_world(position, CollisionWorld.MONSTER_FOOT_OFFSET, CollisionWorld.MONSTER_CAPSULE_RADIUS,
		CollisionWorld.MONSTER_CAPSULE_HEIGHT, velocity, true, self, game.monsters if with_others else [], with_others, player_pos)
	position = cw.out_pos
	velocity = cw.out_vel


func update(delta: float, player_pos: Vector3) -> void:
	if position.y < game.fall_recovery_y and _recover_if_fallen():
		return
	var dt := minf(delta, 0.1)
	var dx := player_pos.x - position.x
	var dz := player_pos.z - position.z
	var dist_sq := dx * dx + dz * dz
	_tick_stench(dt, dist_sq)

	if hp_bar != null:
		if state == State.DEATH or dist_sq > HP_BAR_DISTANCE_SQ:
			if hp_bar.visible:
				hp_bar.visible = false
		else:
			if not hp_bar.visible:
				hp_bar.visible = true
			var bar_position := Vector3(position.x, position.y + health_bar_height, position.z)
			if hp_bar.position != bar_position:
				hp_bar.position = bar_position

	if is_grounded:
		if state == State.DEATH and anim_complete and weapon_mesh == null:
			return
		var aggro_r: float = config.aggroRadius
		if state == State.IDLE and dist_sq > aggro_r * aggro_r:
			if dist_sq <= 1200.0 * 1200.0:
				_tick_ambient_noise(dt, sqrt(dist_sq))
			if dist_sq <= ANIMATION_DISTANCE * ANIMATION_DISTANCE:
				_update_morph_targets(dt)
			elif dist_sq > DORMANT_DISTANCE * DORMANT_DISTANCE:
				dormant = true
			return

	var dist := sqrt(dist_sq)
	var est_dy := absf(velocity.y * dt)
	var sub_steps := maxi(1, ceili(est_dy / 12.0))
	var sub_dt := dt / sub_steps
	for s in sub_steps:
		velocity.y -= 1600.0 * sub_dt
		position.y += velocity.y * sub_dt
		_resolve(false, player_pos)
		if is_grounded:
			break

	if position.y < game.fall_recovery_y and _recover_if_fallen():
		return

	if state == State.DEATH:
		_sync_transforms()
		if weapon_mesh != null:
			game.remove_level_object(weapon_mesh)
			weapon_mesh.queue_free()
			weapon_mesh = null
		_update_morph_targets(dt)
		return

	state_timer += dt
	_tick_regen(dt)
	if attack_cooldown > 0.0:
		attack_cooldown = maxf(0.0, attack_cooldown - dt)
	var target_angle := atan2(dx, dz)
	_tick_ambient_noise(dt, dist)
	var attack_dist := _attack_distance_to(player_pos)

	var los: bool = not config.canCastSpells
	if config.canCastSpells and state != State.IDLE and attack_dist <= config.attackRange:
		los_timer -= dt
		if los_timer <= 0.0:
			los_timer = 0.12 + randf() * 0.06
			has_los = game.collision.has_clear_attack_path(position + Vector3(0, 40, 0), player_pos + Vector3(0, 20, 0))
		los = has_los
	var can_attack: bool = attack_dist <= config.attackRange and los \
		and (config.canCastSpells or _melee_height_ok(player_pos))

	match state:
		State.IDLE:
			set_animation(ANIMS.STAND)
			if dist <= config.aggroRadius:
				set_state(State.ALERT)
		State.ALERT:
			_smooth_turn(target_angle, dt)
			if dist > config.deaggroRadius:
				set_state(State.IDLE)
			elif can_attack:
				set_state(State.ATTACK)
			elif state_timer >= config.alertDuration:
				set_state(State.CHASE)
			else:
				_active_animation(ANIMS.STAND, dt, dist)
		State.CHASE:
			_smooth_turn(target_angle, dt)
			if can_attack:
				if attack_cooldown <= 0.0:
					set_state(State.ATTACK)
				elif config.canCastSpells:
					if _active_animation(ANIMS.RUN, dt, dist):
						_tactical_movement(dt, dist, player_pos)
				else:
					_active_animation(ANIMS.STAND, dt, dist)
			elif dist > config.deaggroRadius:
				set_state(State.IDLE)
			elif _active_animation(ANIMS.RUN, dt, dist):
				if dist > config.stopDistance:
					if personality == "CUNNING" and not config.canCastSpells:
						_weave_forward(dt, player_pos)
					else:
						_move_forward(dt, player_pos)
				elif config.canCastSpells:
					_tactical_movement(dt, dist, player_pos)
		State.ATTACK:
			set_animation(ANIMS.ATTACK)
			_smooth_turn(target_angle, dt)
			if not has_dealt_damage:
				var anim := current_anim
				var total_duration: float = (anim.end - anim.start + 1) / anim.fps
				if config.canCastSpells and not is_melee_attack:
					var spell_color := 0xff5500 if pending_spell == "FIREBALL" else (0x00ffff if pending_spell == "LIGHTNING" else 0x38bdf8)
					for p in 3:
						var off := randf() * TAU
						var rad := 15.0 + randf() * 20.0
						game.fx.emit_particle(position.x + cos(off) * rad, position.y + 40.0 + (randf() - 0.5) * 20.0,
							position.z + sin(off) * rad, (randf() - 0.5) * 40.0, 40.0 + randf() * 60.0, (randf() - 0.5) * 40.0,
							spell_color, 10.0, 0.4)
					if anim_timer >= total_duration * 0.5:
						has_dealt_damage = true
						if attack_dist <= config.attackRange:
							has_los = game.collision.has_line_of_sight(position + Vector3(0, 40, 0), player_pos + Vector3(0, 20, 0))
							los_timer = 0.12 + randf() * 0.06
						if attack_dist <= config.attackRange and has_los:
							game.launch_monster_projectile(self, pending_spell if pending_spell != "" else "MAGIC MISSILE", player_pos)
				else:
					if anim_timer >= total_duration * 0.5:
						has_dealt_damage = true
						var ws: String = config.get("weaponSound", "swish4.wav")
						if dist <= 1200.0:
							game.audio.play_world_sound(ws, position, 0.7)
						if _in_melee_reach(player_pos):
							game.damage_player(config.damage)
			if anim_complete:
				attack_cooldown = config.spellCooldown if config.spellCooldown > 0.0 else 0.5
				if not is_melee_attack:
					attack_cooldown *= float(SPELL_RECOVERY_SCALE[config.spellLevel])
				attack_cooldown *= attack_cooldown_scale
				has_dealt_damage = false
				pending_spell = ""
				set_state(State.CHASE if dist <= config.deaggroRadius else State.IDLE)
		State.HURT:
			if anim_complete:
				if _should_flee():
					has_fled = true
					set_state(State.FLEE)
					_bark("Run away!", 1.0)
				else:
					set_state(State.CHASE)
		State.FLEE:
			_smooth_turn(target_angle + PI, dt)
			set_animation(ANIMS.RUN)
			_move_forward(dt, player_pos)
			if dist > config.deaggroRadius:
				set_state(State.IDLE)
			elif state_timer >= COWARD_FLEE_TIME:
				set_state(State.CHASE)
				_bark("Fine, I'll fight!", 1.0)

	if _recover_if_fallen():
		return
	_sync_transforms()
	_update_morph_targets(dt)


func _attack_distance_to(player_pos: Vector3) -> float:
	# Compare feet so the player's eye origin and the monster's lower origin
	# don't reduce attack reach when both stand on the same floor.
	var player_feet := player_pos - Vector3(0, CollisionWorld.EYE_HEIGHT, 0)
	var monster_feet := position - Vector3(0, CollisionWorld.MONSTER_FOOT_OFFSET, 0)
	return monster_feet.distance_to(player_feet)


func _melee_height_ok(player_pos: Vector3) -> bool:
	var player_feet_y := player_pos.y - CollisionWorld.EYE_HEIGHT
	var monster_feet_y := position.y - CollisionWorld.MONSTER_FOOT_OFFSET
	return absf(player_feet_y - monster_feet_y) <= MELEE_VERTICAL_REACH


func _in_melee_reach(player_pos: Vector3) -> bool:
	if _attack_distance_to(player_pos) > MELEE_REACH or not _melee_height_ok(player_pos):
		return false
	return game.collision.has_clear_attack_path(position + Vector3(0, 40, 0), player_pos + Vector3(0, -40, 0))


func _recover_if_fallen() -> bool:
	if position.y >= game.fall_recovery_y:
		return false
	push_warning("%s fell below the map; returning to startpos." % name)
	position = game.player_start_pos
	velocity = Vector3.ZERO
	is_grounded = false
	has_los = false
	los_timer = 0.0
	pending_spell = ""
	has_dealt_damage = false
	if state != State.DEATH:
		set_state(State.IDLE)
		set_animation(ANIMS.STAND, true)
		attack_cooldown = 0.5
	_sync_transforms()
	_update_morph_targets(0.0)
	if hp_bar != null:
		hp_bar.position = position + Vector3(0, health_bar_height, 0)
		hp_bar.visible = state != State.DEATH
	return true


func _tactical_movement(dt: float, dist: float, player_pos: Vector3) -> void:
	strafe_timer -= dt
	if strafe_timer <= 0.0:
		strafe_dir = 1.0 if randf() < 0.5 else -1.0
		strafe_timer = 1.0 + randf() * 1.5
	var dx := player_pos.x - position.x
	var dz := player_pos.z - position.z
	var length := sqrt(dx * dx + dz * dz)
	if length < 0.001:
		return
	var move_x := (-dz / length) * strafe_dir
	var move_z := (dx / length) * strafe_dir
	var stop_dist: float = config.stopDistance if config.stopDistance > 0.0 else 250.0
	if dist < stop_dist * 0.8:
		move_x -= (dx / length) * 0.7
		move_z -= (dz / length) * 0.7
	var speed: float = config.moveSpeed * 0.65
	_move_horizontal(Vector3(move_x, 0, move_z) * speed * dt, player_pos)


func _smooth_turn(target_angle: float, dt: float) -> void:
	var diff := target_angle - rotation_y
	while diff > PI:
		diff -= TAU
	while diff < -PI:
		diff += TAU
	var max_turn: float = config.turnRate * dt
	rotation_y += clampf(diff, -max_turn, max_turn)


func _move_forward(dt: float, player_pos: Vector3) -> void:
	var move_dist: float = config.moveSpeed * dt
	_move_horizontal(Vector3(sin(rotation_y), 0, cos(rotation_y)) * move_dist, player_pos)


## Zig-zags toward the player so cunning monsters are harder to line up a hit on.
func _weave_forward(dt: float, player_pos: Vector3) -> void:
	var heading := rotation_y + sin(state_timer * 3.0) * 0.7
	var move_dist: float = config.moveSpeed * dt
	_move_horizontal(Vector3(sin(heading), 0, cos(heading)) * move_dist, player_pos)


func _move_horizontal(displacement: Vector3, player_pos: Vector3) -> void:
	# Keep each move on the near side of thin walls, even during a long frame.
	var max_step := CollisionWorld.MONSTER_CAPSULE_RADIUS * 0.5
	var steps := maxi(1, ceili(displacement.length() / max_step))
	var step := displacement / steps
	for s in steps:
		position += step
		_resolve(true, player_pos)


func set_state(new_state: int, quiet: bool = false) -> void:
	if state == new_state or state == State.DEATH:
		return
	dormant = false
	var old_state := state
	state = new_state
	dead = new_state == State.DEATH
	state_timer = 0.0
	var player_pos: Vector3 = game.player_position()
	if new_state == State.IDLE and current_anim.name in GESTURES:
		set_animation(ANIMS.STAND)
	if new_state == State.ATTACK:
		has_dealt_damage = false
		var d := _attack_distance_to(player_pos)
		if config.canCastSpells and d <= 115.0 and _melee_height_ok(player_pos):
			is_melee_attack = true
			pending_spell = ""
		elif config.canCastSpells and not config.spells.is_empty():
			is_melee_attack = false
			pending_spell = config.spells[randi() % config.spells.size()]
			if pending_spell == "MAGIC MISSILE":
				game.audio.play_world_sound("spell1.wav", position, 0.8, true)
			elif pending_spell == "FIREBALL":
				game.audio.play_world_sound("fireball.wav", position, 0.8, true)
			elif pending_spell == "LIGHTNING":
				game.audio.play_world_sound("spell3.wav", position, 0.8, true)
		else:
			is_melee_attack = true
			pending_spell = ""
	if old_state == State.IDLE and (new_state == State.ALERT or new_state == State.CHASE) and not quiet:
		_play_noise(position.distance_to(player_pos))
		_bark()
		if personality == "PACK_LEADER":
			_rally()


func take_damage(damage: float) -> void:
	if state == State.DEATH:
		return
	health -= damage
	regen_delay = float(config.get("regenDelay", 0.0))
	update_health_bar()
	var dist := position.distance_to(game.player_position())
	if health <= 0.0:
		health = 0.0
		update_health_bar()
		set_state(State.DEATH)
		bbox.make_empty()
		var deaths := [ANIMS.DEATH1, ANIMS.DEATH2, ANIMS.DEATH3]
		set_animation(deaths[randi() % 3], true)
		if dist <= 1200.0:
			game.audio.play_world_sound(config.get("deathSound", "die.wav"), position, 0.7)
		game.drop_treasure(position)
		game.award_player_xp(roundi(config.maxHealth * 2 * float(config.get("xpMult", 1.0))))
		if dist <= 600.0:
			game.vibrate(150, 0.7, 0.5)
	else:
		_check_enrage(true)
		set_state(State.HURT)
		var pains := [ANIMS.PAIN1, ANIMS.PAIN2, ANIMS.PAIN3]
		set_animation(pains[randi() % 3], true)
		if dist <= 1200.0:
			game.audio.play_world_sound(config.get("painSound", "impact.wav"), position, 0.7)
		if dist <= 600.0:
			game.vibrate(110, 0.6, 0.35)


# Restores a saved monster (dead ones stay on the floor in their final death pose).
func restore_snapshot(s: Dictionary) -> void:
	dormant = false
	position = Vector3(s.x, s.y, s.z)
	rotation_y = s.r
	_sync_transforms()
	health = clampf(s.hp, 0.0, config.maxHealth)
	if int(s.get("d", 0)) == 0 and health > 0.0:
		_check_enrage(false)
		update_health_bar()
		return
	health = 0.0
	state = State.DEATH
	dead = true
	set_animation(ANIMS.DEATH1, true)
	anim_timer = 1e6
	if weapon_mesh != null:
		game.remove_level_object(weapon_mesh)
		weapon_mesh.queue_free()
		weapon_mesh = null
	_update_morph_targets(0.0)
	bbox.make_empty()
	update_health_bar()
	if hp_bar != null:
		hp_bar.visible = false
