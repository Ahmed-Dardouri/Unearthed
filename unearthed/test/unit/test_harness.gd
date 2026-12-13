extends GutTest
# Proves the runner works: node lifecycle, awaiting frames, pure-logic asserts.

func test_pure_logic() -> void:
	var t := 0.15
	t = maxf(0.0, t - 0.2)
	assert_eq(t, 0.0, "cooldown clamp")

func test_await_frames() -> void:
	await wait_frames(2)
	assert_true(is_inside_tree(), "test node runs in the scene tree")
