extends "res://addons/gut/test.gd"

var mod_root = ProjectSettings.globalize_path("res://").plus_file("..").simplify_path()
var Tool = load(mod_root.plus_file("scripts/tool/BuildingPlannerTool.gd"))
var UI = load(mod_root.plus_file("scripts/tool/BuildingPlannerToolUI.gd"))

class FakeGuidesApi:
	extends Reference
	signal marker_type_changed(marker_type)
	signal overlap_mode_changed(mode)

	var active_marker_type = "Line"
	var overlap_mode = "normal"
	var acquired_owner = ""
	var acquired_config = {}
	var mouse_over_top_bar = false
	var release_count = 0
	var wheel_calls = []
	var menu_calls = []
	var menu_open = false
	var nearest_marker = null

	func is_ready(): return true
	func get_tool_state(): return {"ready": true, "active_marker_type": active_marker_type}
	func adjust_placement_with_wheel(direction: int, alt_held: bool) -> bool:
		wheel_calls.append([direction, alt_held])
		return true
	func find_nearest_marker_by_geometry_quiet(_coords: Vector2, _radius: float = 100.0):
		return nearest_marker
	func open_marker_context_menu(world_pos: Vector2, screen_pos: Vector2, options: Dictionary = {}) -> bool:
		menu_calls.append([world_pos, screen_pos, options])
		menu_open = true
		return true
	func close_marker_context_menu() -> void:
		menu_open = false
	func is_marker_context_menu_open() -> bool:
		return menu_open
	func set_marker_type(t: String) -> bool:
		active_marker_type = t
		emit_signal("marker_type_changed", t)
		return true
	func set_overlap_mode(m: String) -> bool:
		overlap_mode = m
		emit_signal("overlap_mode_changed", m)
		return true
	func get_overlap_mode() -> String:
		return overlap_mode
	func acquire_top_bar(owner_id: String, config: Dictionary = {}) -> bool:
		acquired_owner = owner_id
		acquired_config = config.duplicate()
		return true
	func release_top_bar(owner_id: String) -> bool:
		if acquired_owner != owner_id: return false
		acquired_owner = ""
		acquired_config = {}
		release_count += 1
		return true
	func is_mouse_over_top_bar() -> bool:
		return mouse_over_top_bar

class FakeRoomBuilder:
	var active_sub_mode = 0
	var active_fill_mode = 0
	var active_outline_mode = 0
	var active_outline_index = 0
	var outlines = []
	var shape_angle_offset = 0.0
	var shape_scale_factor = 1.0
	var _pattern_fill = null
	var _smart_tile_fill = null
	var _wall_builder = null
	var _path_builder = null
	func stop_preview(): pass
	func on_map_changed(): pass

class FakeFeature:
	signal border_changed(mesh, disabled)
	var active_rotation = 0.0
	var active_outline = false
	var active_offset = 0.0
	var active_reverse_direction = false
	var active_shadow = true
	var active_joint = 1
	var active_width = 1.0
	var active_sorting = 0
	var active_type = 0
	var active_placement_mode = 0
	var active_blend_distance = 1.5
	var active_texture = null
	var active_color = Color.white
	var active_layer = 100
	var active_erase = false

class FakeGlobal:
	var Root = ""
	var API = null
	var Editor = null
	var World = null
	var WorldUI = null
	var ModMapData = {}

class FakeMod:
	var Global = null
	var Script = null

func test_top_bar_integration_switches_modes_syncs_fill_panel_and_binds_overlap():
	var mod = FakeMod.new()
	mod.Global = FakeGlobal.new()
	mod.Global.Root = mod_root + "/"
	var tool = Tool.new(mod)
	var api = FakeGuidesApi.new()
	tool._gl_api = api
	tool._pattern_fill = FakeFeature.new()
	tool._smart_tile_fill = FakeFeature.new()
	tool._wall_builder = FakeFeature.new()
	tool._path_builder = FakeFeature.new()
	tool._roof_builder = FakeFeature.new()
	tool._water_fill = FakeFeature.new()
	tool._room_builder = FakeRoomBuilder.new()

	var panel = VBoxContainer.new()
	add_child_autofree(panel)
	var ui = UI.new(tool, null)
	ui.build(panel)
	tool._ui = ui

	tool.Enable()
	assert_eq(api.acquired_owner, Tool.TOP_BAR_OWNER_ID)
	assert_eq(api.acquired_config.disabled_marker_types, ["Line", "Path"])
	assert_true(api.acquired_config.disable_action_modes)
	assert_eq(api.acquired_config.disabled_overlap_modes, ["cut"])
	assert_true(api.acquired_config.disable_template_capture)
	assert_eq(api.acquired_config.overlap_enabled_marker_types, ["Shape", "Template"])
	assert_eq(api.acquired_config.custom_settings_panels.get("Fill"), ui.get_top_fill_panel())
	assert_eq(api.active_marker_type, "Fill")
	assert_false(ui._mode_card.visible)

	# Switch Fill tools via Row 2 buttons and edit compact settings.
	ui._top_fill_buttons[Tool.Mode.WALL_BUILDER].emit_signal("pressed")
	assert_eq(tool._active_mode, Tool.Mode.WALL_BUILDER)
	assert_true(ui._top_fill_subpanels[Tool.Mode.WALL_BUILDER].visible)
	ui._top_fill_controls["wb_offset"].value = 24.0
	assert_eq(tool._wall_builder.active_offset, 24.0)
	assert_eq(ui._wb_wall_panel.offset_spin.value, 24.0)
	ui._wb_wall_panel.bevel_check.pressed = false
	assert_false(ui._top_fill_controls["wb_bevel"].pressed)

	# Clicking Shape in GuidesLines top bar switches BuildingPlanner to Room Builder.
	api.set_marker_type("Shape")
	assert_eq(tool._active_mode, Tool.Mode.ROOM_BUILDER)
	assert_true(ui._rb_section.visible)

	# Clicking Overlap buttons in GuidesLines updates RoomBuilder.active_sub_mode; cut is ignored.
	api.set_overlap_mode("conforming")
	assert_eq(tool._room_builder.active_sub_mode, 2)
	assert_eq(ui.get_rb_sub_mode(), 2)
	api.set_overlap_mode("cut")
	assert_eq(tool._room_builder.active_sub_mode, 2)

	# Setting sub-mode from Room Builder (e.g. template load) pushes to GuidesLines Overlap bar.
	ui.set_rb_sub_mode(3, true)
	assert_eq(api.overlap_mode, "wrapping")

	# Room scroll delegates to GuidesLines directly without accumulating double overrides.
	assert_false(ui._rb_override_label.visible)
	assert_false(ui._rb_override_reset.visible)
	tool.handle_room_scroll(1, false)
	tool.handle_room_scroll(-1, true)
	assert_eq(api.wheel_calls, [[1, false], [-1, true]])
	assert_eq(tool._room_builder.shape_angle_offset, 0.0)
	assert_eq(tool._room_builder.shape_scale_factor, 1.0)

	# Difference mode suppresses room texture preview in BuildingPlannerOverlay.
	var OverlayClass = load(mod_root.plus_file("scripts/overlay/BuildingPlannerOverlay.gd"))
	var overlay = OverlayClass.new()
	add_child_autofree(overlay)
	overlay._room_preview_state = ["stale"]
	var diff_room = {"active_sub_mode": 4, "SubMode": {"DIFFERENCE": 4}}
	overlay.refresh_room_preview(diff_room, Vector2.ZERO, {})
	assert_eq(overlay._room_preview_state, [])

	# Clicking Fill returns to last Fill-family tool (Wall Builder).
	api.set_marker_type("Fill")
	assert_eq(tool._active_mode, Tool.Mode.WALL_BUILDER)

	# Right-click opens GuidesLines context menu with Shape- or Path-appropriate actions.
	api.nearest_marker = {"id": 1, "marker_type": "Shape"}
	assert_true(tool.handle_canvas_right_click(Vector2(50, 60), Vector2(10, 20)))
	assert_eq(api.menu_calls[-1][2].actions, ["pick_settings", "save_template", "delete"])
	api.nearest_marker = {"id": 2, "marker_type": "Path"}
	assert_true(tool.handle_canvas_right_click(Vector2(70, 80), Vector2(30, 40)))
	assert_eq(api.menu_calls[-1][2].actions, ["save_template", "delete"])
	assert_true(api.menu_open)

	# Disable releases top bar, closes context menu, and restores mode card.
	tool.Disable()
	assert_false(api.menu_open)
	assert_eq(api.acquired_owner, "")
	assert_eq(api.release_count, 1)
	assert_true(ui._mode_card.visible)
	assert_false(ui.get_top_fill_panel().visible)
	tool.shutdown()
