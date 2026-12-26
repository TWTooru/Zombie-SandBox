class_name PixelArtGenerator
extends RefCounted

## Procedural 16x16 pixel-art generator with static texture caching for agents and town tiles.

const SPRITE_SIZE: int = 16
const TILE_COUNT: int = 18

static var _frame_cache: Dictionary = {}


## Returns 2 cached 16x16 pixel-art walk cycle frames for the given role and mutation.
static func get_character_frames(role: int, mutation: int) -> Array[ImageTexture]:
	var key := Vector2i(role, mutation)
	if not _frame_cache.has(key):
		var frames: Array[ImageTexture] = [
			_build_character_frame(role, mutation, 0),
			_build_character_frame(role, mutation, 1),
		]
		_frame_cache[key] = frames
	var out: Array[ImageTexture] = []
	out.assign(_frame_cache[key])
	return out


## Creates the 288x16 (18 tiles of 16x16) town tileset atlas matching TownMap tile indices 0..17.
static func create_town_tileset_texture() -> ImageTexture:
	var img := Image.create(SPRITE_SIZE * TILE_COUNT, SPRITE_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for idx in range(TILE_COUNT):
		_paint_town_tile(img, idx, idx * SPRITE_SIZE)
	return ImageTexture.create_from_image(img)


static func _build_character_frame(role: int, mutation: int, frame_idx: int) -> ImageTexture:
	var img := Image.create(SPRITE_SIZE, SPRITE_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	var palette := _palette_for(role, mutation)
	var outline: Color = palette["outline"]
	var head_top: Color = palette["head_top"]
	var skin: Color = palette["skin"]
	var eye: Color = palette["eye"]
	var torso: Color = palette["torso"]
	var torso_shade: Color = palette["torso_shade"]
	var legs: Color = palette["legs"]
	var boots: Color = palette["boots"]

	var is_zombie: bool = role == AgentStats.Role.ZOMBIE
	var is_brute: bool = is_zombie and mutation == AgentStats.Mutation.BRUTE
	var is_runner: bool = is_zombie and mutation == AgentStats.Mutation.RUNNER
	var is_stalker: bool = is_zombie and mutation == AgentStats.Mutation.STALKER
	var is_armed: bool = role == AgentStats.Role.ARMED

	var y_bob: int = -1 if frame_idx == 1 else 0

	# Head crown / hair / helmet (rows 2..3)
	for x in range(5, 11):
		_set_px(img, x, 2 + y_bob, head_top)
		_set_px(img, x, 3 + y_bob, head_top)
	if is_armed:
		# Tactical helmet brim
		_set_px(img, 4, 3 + y_bob, head_top.darkened(0.2))
		_set_px(img, 11, 3 + y_bob, head_top.darkened(0.2))

	# Face & eyes (rows 4..6)
	for y in range(4, 7):
		for x in range(5, 11):
			_set_px(img, x, y + y_bob, skin)
	# Eyes
	_set_px(img, 6, 4 + y_bob, eye)
	_set_px(img, 9, 4 + y_bob, eye)
	if is_stalker:
		# Subtle violet eye glow halo
		_set_px(img, 6, 5 + y_bob, eye.darkened(0.45))
		_set_px(img, 9, 5 + y_bob, eye.darkened(0.45))

	# Torso & shoulders (rows 7..11)
	var torso_left: int = 3 if is_brute else (5 if is_runner else 4)
	var torso_right: int = 12 if is_brute else (10 if is_runner else 11)
	for y in range(7, 12):
		for x in range(torso_left, torso_right + 1):
			var c: Color = torso_shade if (x == torso_left or x == torso_right or y == 11) else torso
			_set_px(img, x, y + y_bob, c)

	if is_armed:
		# Tactical belt & chest strap
		_set_px(img, 7, 8 + y_bob, torso_shade.lightened(0.18))
		_set_px(img, 8, 9 + y_bob, torso_shade.lightened(0.18))
	elif is_brute:
		# Broad muscular chest ridge
		for x in range(5, 11):
			_set_px(img, x, 8 + y_bob, skin.darkened(0.15))

	# Arms (swing on frame 1; zombies reach forward)
	var left_arm_y: int = 8 + y_bob + (1 if frame_idx == 1 else 0)
	var right_arm_y: int = 8 + y_bob + (0 if frame_idx == 1 else 1)
	if is_zombie:
		var arm_col: Color = skin.darkened(0.1)
		_set_px(img, torso_left - 1, 8 + y_bob, arm_col)
		_set_px(img, torso_right + 1, 8 + y_bob, arm_col)
		_set_px(img, torso_right + 2, 8 + y_bob + (1 if frame_idx == 1 else 0), arm_col)
		if is_brute:
			_set_px(img, 2, 9 + y_bob, arm_col)
			_set_px(img, 13, 9 + y_bob, arm_col)
			_set_px(img, 2, 10 + y_bob, arm_col)
			_set_px(img, 13, 10 + y_bob, arm_col)
	else:
		_set_px(img, 3, left_arm_y, torso_shade)
		_set_px(img, 3, left_arm_y + 1, skin)
		_set_px(img, 12, right_arm_y, torso_shade)
		_set_px(img, 12, right_arm_y + 1, skin)

	# Weapon pixel silhouette for ARMED
	if is_armed:
		var gun_metal := Color(0.22, 0.24, 0.28)
		var gun_light := Color(0.42, 0.46, 0.52)
		var gun_grip := Color(0.45, 0.28, 0.16)
		_set_px(img, 11, 9 + y_bob, gun_grip)
		_set_px(img, 12, 9 + y_bob, gun_metal)
		_set_px(img, 13, 8 + y_bob, gun_light)
		_set_px(img, 14, 8 + y_bob, gun_metal)
		_set_px(img, 15, 8 + y_bob, gun_light)
		_set_px(img, 12, 10 + y_bob, gun_grip)

	# Legs & boots (rows 12..15, stride alternates between frames)
	var left_leg_x: int = 5 if frame_idx == 0 else 4
	var right_leg_x: int = 9 if frame_idx == 0 else 10
	var left_stride: int = 0 if frame_idx == 0 else -1
	var right_stride: int = -1 if frame_idx == 0 else 0

	for dx in range(2):
		for dy in range(2):
			_set_px(img, left_leg_x + dx, 12 + dy + left_stride, legs)
			_set_px(img, right_leg_x + dx, 12 + dy + right_stride, legs)
		_set_px(img, left_leg_x + dx, 14 + left_stride, boots)
		_set_px(img, right_leg_x + dx, 14 + right_stride, boots)

	_apply_dark_outline(img, outline)
	return ImageTexture.create_from_image(img)


static func _palette_for(role: int, mutation: int) -> Dictionary:
	if role == AgentStats.Role.ARMED:
		return {
			"outline": Color(0.08, 0.09, 0.11),
			"head_top": Color(0.28, 0.36, 0.24),
			"skin": Color(0.88, 0.72, 0.58),
			"eye": Color(0.10, 0.12, 0.16),
			"torso": Color(0.25, 0.35, 0.44),
			"torso_shade": Color(0.17, 0.24, 0.31),
			"legs": Color(0.22, 0.24, 0.29),
			"boots": Color(0.14, 0.12, 0.11),
		}
	if role == AgentStats.Role.ZOMBIE:
		match mutation:
			AgentStats.Mutation.RUNNER:
				return {
					"outline": Color(0.13, 0.04, 0.05),
					"head_top": Color(0.50, 0.16, 0.18),
					"skin": Color(0.74, 0.28, 0.28),
					"eye": Color(1.00, 0.85, 0.25),
					"torso": Color(0.46, 0.17, 0.20),
					"torso_shade": Color(0.32, 0.11, 0.14),
					"legs": Color(0.26, 0.14, 0.16),
					"boots": Color(0.16, 0.09, 0.10),
				}
			AgentStats.Mutation.STALKER:
				return {
					"outline": Color(0.07, 0.04, 0.12),
					"head_top": Color(0.24, 0.16, 0.36),
					"skin": Color(0.40, 0.30, 0.54),
					"eye": Color(0.92, 0.45, 1.00),
					"torso": Color(0.24, 0.18, 0.34),
					"torso_shade": Color(0.16, 0.11, 0.24),
					"legs": Color(0.15, 0.12, 0.22),
					"boots": Color(0.10, 0.08, 0.15),
				}
			AgentStats.Mutation.BRUTE:
				return {
					"outline": Color(0.10, 0.03, 0.04),
					"head_top": Color(0.34, 0.10, 0.12),
					"skin": Color(0.48, 0.15, 0.18),
					"eye": Color(1.00, 0.42, 0.18),
					"torso": Color(0.38, 0.12, 0.15),
					"torso_shade": Color(0.25, 0.08, 0.10),
					"legs": Color(0.20, 0.14, 0.16),
					"boots": Color(0.12, 0.08, 0.09),
				}
			_:
				return {
					"outline": Color(0.08, 0.11, 0.08),
					"head_top": Color(0.33, 0.41, 0.32),
					"skin": Color(0.51, 0.62, 0.49),
					"eye": Color(0.86, 0.92, 0.52),
					"torso": Color(0.34, 0.38, 0.33),
					"torso_shade": Color(0.24, 0.27, 0.23),
					"legs": Color(0.22, 0.25, 0.24),
					"boots": Color(0.14, 0.15, 0.14),
				}
	# CIVILIAN
	return {
		"outline": Color(0.09, 0.08, 0.10),
		"head_top": Color(0.46, 0.30, 0.20),
		"skin": Color(0.92, 0.76, 0.62),
		"eye": Color(0.12, 0.14, 0.18),
		"torso": Color(0.28, 0.56, 0.72),
		"torso_shade": Color(0.20, 0.41, 0.55),
		"legs": Color(0.24, 0.30, 0.44),
		"boots": Color(0.17, 0.14, 0.12),
	}


static func _set_px(img: Image, x: int, y: int, col: Color) -> void:
	if x < 0 or x >= SPRITE_SIZE or y < 0 or y >= SPRITE_SIZE:
		return
	img.set_pixel(x, y, col)


static func _apply_dark_outline(img: Image, outline_col: Color) -> void:
	var to_outline: Array[Vector2i] = []
	for y in range(SPRITE_SIZE):
		for x in range(SPRITE_SIZE):
			if img.get_pixel(x, y).a > 0.0:
				continue
			var touches_solid := false
			for offset: Vector2i in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var nx: int = x + offset.x
				var ny: int = y + offset.y
				if nx >= 0 and nx < SPRITE_SIZE and ny >= 0 and ny < SPRITE_SIZE:
					if img.get_pixel(nx, ny).a > 0.0:
						touches_solid = true
						break
			if touches_solid:
				to_outline.append(Vector2i(x, y))
	for pos: Vector2i in to_outline:
		img.set_pixel(pos.x, pos.y, outline_col)


static func _paint_town_tile(img: Image, tile_idx: int, ox: int) -> void:
	for py in range(SPRITE_SIZE):
		for px in range(SPRITE_SIZE):
			var col := Color.BLACK
			match tile_idx:
				TownMap.TILE_GRASS:
					col = Color(0.17, 0.31, 0.19)
					if (px * 7 + py * 13) % 11 == 0:
						col = Color(0.13, 0.25, 0.15)
					elif (px * 5 + py * 3) % 17 == 0:
						col = Color(0.24, 0.40, 0.24)
				TownMap.TILE_ROAD:
					col = Color(0.20, 0.21, 0.25)
					if (py == 7 or py == 8) and (px % 5 < 2):
						col = Color(0.62, 0.58, 0.34)
					elif (px * 3 + py * 7) % 19 == 0:
						col = Color(0.25, 0.26, 0.30)
				TownMap.TILE_WALL:
					col = Color(0.42, 0.32, 0.29)
					var brick_row: int = int(py / 4)
					var is_mortar: bool = (py % 4 == 0) or ((px + brick_row * 4) % 8 == 0)
					if is_mortar:
						col = Color(0.24, 0.20, 0.19)
					elif py % 4 == 1:
						col = Color(0.49, 0.38, 0.34)
				TownMap.TILE_HOSPITAL_FLOOR:
					col = Color(0.76, 0.83, 0.87)
					if px == 0 or py == 0:
						col = Color(0.60, 0.68, 0.74)
					var in_v_cross: bool = (px >= 7 and px <= 8) and (py >= 4 and py <= 11)
					var in_h_cross: bool = (py >= 7 and py <= 8) and (px >= 4 and px <= 11)
					if in_v_cross or in_h_cross:
						col = Color(0.84, 0.22, 0.24)
				TownMap.TILE_ARMORY_FLOOR:
					col = Color(0.31, 0.35, 0.33)
					if px == 0 or py == 0 or px == 15 or py == 15:
						col = Color(0.22, 0.25, 0.24)
					elif (px == 2 or px == 13) and (py == 2 or py == 13):
						col = Color(0.48, 0.53, 0.50)
					elif (px + py) % 8 == 0:
						col = Color(0.36, 0.40, 0.38)
				TownMap.TILE_HOUSE_FLOOR:
					col = Color(0.50, 0.36, 0.24)
					if py % 4 == 0:
						col = Color(0.36, 0.25, 0.16)
					elif (px + int(py / 4) * 5) % 9 == 0:
						col = Color(0.56, 0.41, 0.28)
				TownMap.TILE_DOOR_CLOSED:
					col = Color(0.58, 0.39, 0.20)
					if px <= 1 or px >= 14 or py <= 1 or py >= 14:
						col = Color(0.32, 0.21, 0.12)
					elif px % 4 == 0:
						col = Color(0.45, 0.30, 0.16)
					elif (py == 5 or py == 10) and px >= 2 and px <= 13:
						col = Color(0.28, 0.29, 0.32)
					if (px == 12 or px == 13) and (py == 7 or py == 8):
						col = Color(0.88, 0.75, 0.32)
				TownMap.TILE_DOOR_BROKEN:
					col = Color(0.23, 0.20, 0.17)
					if px <= 1 or px >= 14:
						col = Color(0.36, 0.24, 0.14)
					elif (px * 5 + py * 3) % 7 == 0:
						col = Color(0.52, 0.35, 0.19)
					elif (px + py) % 5 == 0:
						col = Color(0.34, 0.26, 0.20)
				8: # WATER
					col = Color(0.11, 0.28, 0.48)
					if (py == 3 and (px % 6 == 1 or px % 6 == 2)) or (py == 11 and ((px + 3) % 6 == 1 or (px + 3) % 6 == 2)):
						col = Color(0.25, 0.50, 0.74)
					elif (py == 7 and (px % 8 == 2 or px % 8 == 3)) or (py == 14 and ((px + 4) % 8 == 2)):
						col = Color(0.20, 0.43, 0.66)
					elif (px * 3 + py * 5) % 13 == 0:
						col = Color(0.08, 0.22, 0.40)
				9: # BRIDGE
					col = Color(0.35, 0.37, 0.41)
					if py == 0 or py == 15:
						col = Color(0.18, 0.20, 0.24)
					elif py == 1 or py == 14:
						col = Color(0.52, 0.56, 0.60) if (px % 4 != 0) else Color(0.26, 0.28, 0.32)
					elif py == 7 or py == 8:
						col = Color(0.86, 0.78, 0.34) if (px % 6 < 3) else Color(0.35, 0.37, 0.41)
					elif py == 3 or py == 12:
						col = Color(0.76, 0.78, 0.80)
					elif px % 8 == 0:
						col = Color(0.28, 0.30, 0.34)
				10: # SUPERMARKET_FLOOR
					var checker: bool = (int(px / 4) + int(py / 4)) % 2 == 0
					col = Color(0.86, 0.88, 0.90) if checker else Color(0.75, 0.80, 0.85)
					if px % 4 == 0 or py % 4 == 0:
						col = Color(0.65, 0.70, 0.75)
				11: # PRISON_WALL
					col = Color(0.22, 0.24, 0.27)
					if py <= 1 or py >= 14:
						col = Color(0.34, 0.37, 0.42) if (px % 4 != 0) else Color(0.15, 0.17, 0.20)
					elif py == 7 or (px == 0 or px == 8):
						col = Color(0.14, 0.16, 0.19)
					elif (px * 5 + py * 7) % 11 == 0:
						col = Color(0.27, 0.29, 0.33)
				12: # PRISON_FLOOR
					col = Color(0.29, 0.31, 0.34)
					if px % 8 == 0 or py % 8 == 0:
						col = Color(0.20, 0.22, 0.25)
					elif px % 8 == 1 or py % 8 == 1:
						col = Color(0.34, 0.36, 0.40)
					elif (px * 7 + py * 3) % 17 == 0:
						col = Color(0.25, 0.27, 0.30)
				13: # TRANSIT_FLOOR
					col = Color(0.42, 0.45, 0.50)
					if py >= 12 and py <= 13:
						col = Color(0.88, 0.74, 0.18) if ((px + py) % 2 == 0) else Color(0.74, 0.60, 0.14)
					elif px % 4 == 0 or py % 4 == 0:
						col = Color(0.33, 0.36, 0.41)
					elif (px + py) % 7 == 0:
						col = Color(0.47, 0.50, 0.55)
				14: # FARM_FLOOR
					col = Color(0.56, 0.38, 0.21)
					if py % 4 == 0 or ((px + int(py / 4) * 6) % 12 == 0):
						col = Color(0.38, 0.24, 0.13)
					elif (px * 3 + py * 5) % 9 == 0:
						col = Color(0.63, 0.44, 0.25)
				15: # FARMLAND
					col = Color(0.31, 0.21, 0.13)
					if py % 4 == 0:
						col = Color(0.23, 0.15, 0.09)
					elif py % 4 == 2 and (px % 3 != 0):
						col = Color(0.25, 0.55, 0.22)
					elif py % 4 == 1 and (px % 3 == 1):
						col = Color(0.36, 0.68, 0.28)
				TownMap.TILE_STAIRS_UP:
					# Pale steps climbing into the light, with an arrow up.
					col = Color(0.84, 0.81, 0.70).darkened(float(int(py / 3)) * 0.09)
					if py % 3 == 2:
						col = col.darkened(0.35)
					if px <= 1 or px >= 14:
						col = Color(0.33, 0.25, 0.17)
					if (py >= 3 and py <= 6 and absf(px - 7.5) <= float(py - 2)) or (py >= 7 and py <= 12 and (px == 7 or px == 8)):
						col = Color(0.92, 0.55, 0.08)
				TownMap.TILE_STAIRS_DOWN:
					# A dark well with the steps lost below, with an arrow down.
					col = Color(0.07, 0.07, 0.09).lightened(float(int(py / 3)) * 0.07)
					if py % 3 == 2:
						col = col.lightened(0.14)
					if px <= 1 or px >= 14:
						col = Color(0.62, 0.52, 0.36)
					if (py >= 3 and py <= 8 and (px == 7 or px == 8)) or (py >= 9 and py <= 12 and absf(px - 7.5) <= float(13 - py)):
						col = Color(0.45, 0.82, 1.0)
			img.set_pixel(ox + px, py, col)
