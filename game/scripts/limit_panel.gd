class_name LimitPanel
extends PanelContainer
## Slider for the most clods that may exist at once.

const MIN_LIMIT := 100
const MAX_LIMIT := 3000
const STEP := 100

## Survives R, which reloads the scene. 0 means use the project setting.
static var chosen := 0

var slider := HSlider.new()
var _clods: ClodPool
var _title := Label.new()


static func starting_limit() -> int:
	return chosen if chosen > 0 else ProjectSettings.get_setting_with_override("dirt/clod_limit")


func setup(clods: ClodPool) -> void:
	_clods = clods
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 14)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var rows := VBoxContainer.new()
	margin.add_child(rows)
	rows.add_child(_title)
	slider.min_value = MIN_LIMIT
	slider.max_value = MAX_LIMIT
	slider.step = STEP
	slider.custom_minimum_size = Vector2(260, 24)
	# Space and the arrow keys belong to the game.
	slider.focus_mode = Control.FOCUS_NONE
	slider.value = clods.capacity
	slider.value_changed.connect(_on_changed)
	rows.add_child(slider)
	var hint := Label.new()
	hint.text = "Esc frees the mouse. Higher = more dirt, slower."
	hint.add_theme_font_size_override("font_size", 12)
	rows.add_child(hint)
	_show_limit()


func _on_changed(value: float) -> void:
	chosen = int(value)
	_clods.set_limit(chosen)
	_show_limit()


func _show_limit() -> void:
	_title.text = "Clod limit: %d" % _clods.capacity
