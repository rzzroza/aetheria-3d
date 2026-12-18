class_name Minimap
extends Control
## Bottom-right minimap (Task 36): a top-down square around the player with
## one dot per nearby resource, enemy and campfire. main.gd feeds it the
## world state every frame; update_world() throttles the actual rebuild to
## 2 Hz. Drawing uses plain primitives, so it costs a handful of draw calls
## and no textures.


const SIZE := 160.0
const MARGIN := 16.0
## World meters from the player to the map edge.
const RADIUS := 40.0
## Seconds between two rebuilds (at most 2 Hz).
const REFRESH_INTERVAL := 0.5
const DOT_RADIUS := 3.0
const PLAYER_DOT_RADIUS := 4.0

const COLOR_BG := Color(0.02, 0.02, 0.05, 0.62)
const COLOR_BORDER := Color(0.55, 0.65, 0.9, 0.85)
const COLOR_GRID := Color(1.0, 1.0, 1.0, 0.10)
const COLOR_PLAYER := Color.WHITE
const COLOR_TREE := Color8(90, 200, 120)
const COLOR_ROCK := Color8(170, 170, 180)
const COLOR_BUSH := Color8(140, 230, 140)
const COLOR_ENEMY := Color8(230, 70, 80)
const COLOR_CAMPFIRE := Color8(255, 160, 60)

## One dot per visible world object: pos (map-local pixels), color, kind.
var dots: Array = []
## Map center in world space and the player facing, for _draw().
var center := Vector3.ZERO
var heading := 0.0
## How many times the dots were rebuilt (the throttle test uses it).
var refresh_count := 0
var _timer := 0.0


## Places the map in the bottom-right corner of `parent`.
func build(parent: Control) -> void:
	name = "Minimap"
	anchor_left = 1.0
	anchor_top = 1.0
	anchor_right = 1.0
	anchor_bottom = 1.0
	offset_left = -SIZE - MARGIN
	offset_top = -SIZE - MARGIN
	offset_right = -MARGIN
	offset_bottom = -MARGIN
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(self)


## World position -> map-local pixel. +x is right and +z is down (top-down
## view); height is ignored. The center maps to the middle, the radius to
## the edge.
static func project(world: Vector3, map_center: Vector3, radius: float, map_size: float) -> Vector2:
	var half := map_size * 0.5
	if radius <= 0.0:
		return Vector2(half, half)
	return Vector2(
		half + (world.x - map_center.x) / radius * half,
		half + (world.z - map_center.z) / radius * half)


## Whether `world` lies within `radius` of `map_center` on the XZ plane.
static func in_range(world: Vector3, map_center: Vector3, radius: float) -> bool:
	return Vector2(world.x - map_center.x, world.z - map_center.z).length() <= radius


## Feeds one frame of world state. Rebuilds the dots at most every
## REFRESH_INTERVAL seconds and returns whether it did.
func update_world(dt: float, map_center: Vector3, yaw: float, resources: Array,
		enemies: Array, buildings: Array) -> bool:
	_timer += maxf(dt, 0.0)
	if _timer < REFRESH_INTERVAL:
		return false
	_timer = fmod(_timer, REFRESH_INTERVAL)
	refresh(map_center, yaw, resources, enemies, buildings)
	return true


## Rebuilds the dot list from the world state: alive resources, enemies and
## campfires within RADIUS of the player.
func refresh(map_center: Vector3, yaw: float, resources: Array,
		enemies: Array, buildings: Array) -> void:
	center = map_center
	heading = yaw
	dots.clear()
	for resource in resources:
		if resource.depleted or not in_range(resource.position, map_center, RADIUS):
			continue
		dots.append(_dot(resource.position, map_center,
			resource_color(resource.kind), resource_kind_name(resource.kind)))
	for enemy in enemies:
		if in_range(enemy.pos, map_center, RADIUS):
			dots.append(_dot(enemy.pos, map_center, COLOR_ENEMY, "enemy"))
	for building in buildings:
		if building.kind != Inventory.ItemId.CAMPFIRE:
			continue
		if in_range(building.position, map_center, RADIUS):
			dots.append(_dot(building.position, map_center, COLOR_CAMPFIRE, "campfire"))
	refresh_count += 1
	queue_redraw()


func _dot(world: Vector3, map_center: Vector3, color: Color, kind: String) -> Dictionary:
	return {"pos": project(world, map_center, RADIUS, SIZE), "color": color, "kind": kind}


static func resource_color(kind: int) -> Color:
	match kind:
		World.ResourceKind.TREE:
			return COLOR_TREE
		World.ResourceKind.ROCK:
			return COLOR_ROCK
	return COLOR_BUSH


static func resource_kind_name(kind: int) -> String:
	match kind:
		World.ResourceKind.TREE:
			return "tree"
		World.ResourceKind.ROCK:
			return "rock"
	return "bush"


## Hides or shows the map (the Peta button in the meta bar calls this).
func toggle() -> void:
	visible = not visible


## Keeps the map inside the device safe area (insets in UI pixels).
func set_safe_area(insets: Vector4i) -> void:
	offset_left = -SIZE - MARGIN - float(insets.z)
	offset_top = -SIZE - MARGIN - float(insets.w)
	offset_right = -MARGIN - float(insets.z)
	offset_bottom = -MARGIN - float(insets.w)


## Draws the frame, a subtle cross, the dots and the player heading.
func _draw() -> void:
	var map_rect := Rect2(Vector2.ZERO, Vector2(SIZE, SIZE))
	draw_rect(map_rect, COLOR_BG)
	draw_rect(map_rect, COLOR_BORDER, false, 2.0)
	var mid := Vector2(SIZE, SIZE) * 0.5
	draw_line(Vector2(mid.x, 0.0), Vector2(mid.x, SIZE), COLOR_GRID)
	draw_line(Vector2(0.0, mid.y), Vector2(SIZE, mid.y), COLOR_GRID)
	for dot in dots:
		draw_circle(dot["pos"], DOT_RADIUS, dot["color"])
	# Player dot with a heading line: forward is (sin yaw, cos yaw) in XZ,
	# which is (x, y) on the map.
	var forward := Vector2(sin(heading), cos(heading))
	draw_circle(mid, PLAYER_DOT_RADIUS, COLOR_PLAYER)
	draw_line(mid, mid + forward * 12.0, COLOR_PLAYER, 2.0)
