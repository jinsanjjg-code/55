extends CanvasLayer
# In-game searchable catalogue connected to the GMS/62 media endpoints referenced by mapledb.kr.
# Lists and selected previews are cached under user://; original artwork is not bundled.

const API_BASE := "https://maplestory.io/api/gms/62"
const PAGE_SIZE := 500
const CATEGORY_ORDER := ["npc", "mob", "item", "map"]
const CATEGORY_LABELS := {
	"npc": "NPC 전체 목록",
	"mob": "몬스터 도감",
	"item": "아이템 도감",
	"map": "맵 도감"
}
const SOURCE_TYPES := {"npc": "npc", "mob": "mob", "item": "item", "map": "map"}

var _category := "npc"
var _records: Array = []
var _offset := 0
var _loading := false
var _list_request: HTTPRequest
var _detail_request: HTTPRequest
var _image_request: HTTPRequest
var _source_detail_request: HTTPRequest
var _source_index_pending := false
var _source_detail_text := ""
var _api_detail_text := ""
var _category_select: OptionButton
var _search_field: LineEdit
var _results: ItemList
var _status: Label
var _detail: RichTextLabel
var _preview: TextureRect
var _selected_id := 0
var _panel: PanelContainer

func _ready() -> void:
	layer = 30
	_build_ui()
	_panel.visible = false
	_list_request = _make_request("_on_list_completed")
	_detail_request = _make_request("_on_detail_completed")
	_image_request = _make_request("_on_image_completed")
	_source_detail_request = _make_request("_on_source_detail_completed")

func _make_request(callback: String) -> HTTPRequest:
	var request := HTTPRequest.new()
	request.timeout = 45.0
	request.body_size_limit = 0
	add_child(request)
	request.request_completed.connect(Callable(self, callback))
	return request

func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.name = "MapleDBBrowser"
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offset_left = 28
	_panel.offset_top = 28
	_panel.offset_right = -28
	_panel.offset_bottom = -28
	add_child(_panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	_panel.add_child(outer)

	var header := HBoxContainer.new()
	outer.add_child(header)
	var heading := Label.new()
	heading.text = "MapleDB 월드 도감"
	heading.add_theme_font_size_override("font_size", 24)
	header.add_child(heading)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var source_button := Button.new()
	source_button.text = "MapleDB 원문"
	source_button.pressed.connect(_open_source)
	header.add_child(source_button)
	var close := Button.new()
	close.text = "닫기 (J)"
	close.pressed.connect(toggle)
	header.add_child(close)

	var controls := HBoxContainer.new()
	outer.add_child(controls)
	_category_select = OptionButton.new()
	for key in CATEGORY_ORDER:
		_category_select.add_item(CATEGORY_LABELS[key])
		_category_select.set_item_metadata(_category_select.item_count - 1, key)
	controls.add_child(_category_select)
	_category_select.item_selected.connect(_on_category_selected)

	_search_field = LineEdit.new()
	_search_field.placeholder_text = "이름 또는 ID 검색"
	_search_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_field.text_submitted.connect(_filter_records)
	controls.add_child(_search_field)
	var search := Button.new()
	search.text = "검색"
	search.pressed.connect(_filter_records)
	controls.add_child(search)

	_status = Label.new()
	_status.text = "NPC · 목록은 인터넷 연결 후 전체 페이지를 불러옵니다."
	outer.add_child(_status)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(split)

	_results = ItemList.new()
	_results.custom_minimum_size = Vector2(340, 420)
	_results.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_results.item_selected.connect(_on_result_selected)
	split.add_child(_results)

	var detail_column := VBoxContainer.new()
	detail_column.custom_minimum_size = Vector2(500, 420)
	detail_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(detail_column)

	_preview = TextureRect.new()
	_preview.custom_minimum_size = Vector2(320, 190)
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	detail_column.add_child(_preview)

	_detail = RichTextLabel.new()
	_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.scroll_active = true
	_detail.selection_enabled = true
	_detail.text = "항목을 선택하면 상세 능력치·출현 지역·연결 정보와 원본 이미지를 표시합니다."
	detail_column.add_child(_detail)

func toggle() -> void:
	_panel.visible = not _panel.visible
	if _panel.visible:
		_load_category(_category)

func is_open() -> bool:
	return _panel != null and _panel.visible

func get_category_keys() -> Array:
	return CATEGORY_ORDER.duplicate()

func get_list_url(category: String, start_position: int = 0, count: int = PAGE_SIZE) -> String:
	match category:
		"npc":
			return "%s/npc?startAt=%d&count=%d" % [API_BASE, start_position, count]
		"mob":
			return "%s/mob?startPosition=%d&count=%d" % [API_BASE, start_position, count]
		"item":
			return "%s/item?startPosition=%d&count=%d" % [API_BASE, start_position, count]
		"map":
			return "%s/map?startPosition=%d&count=%d" % [API_BASE, start_position, count]
	return ""

func get_source_list_url(category: String) -> String:
	match category:
		"npc":
			return "https://mapledb.kr/npc.php"
		"mob":
			return "https://mapledb.kr/mob.php"
		"item":
			return "https://mapledb.kr/item.php"
		"map":
			return "https://mapledb.kr/map.php"
	return "https://mapledb.kr/"

func get_detail_url(category: String, entity_id: int) -> String:
	if not CATEGORY_ORDER.has(category) or entity_id <= 0:
		return ""
	return "%s/%s/%d" % [API_BASE, category, entity_id]

func get_image_url(category: String, entity_id: int) -> String:
	match category:
		"npc", "mob", "item":
			return "%s/%s/%d/icon" % [API_BASE, category, entity_id]
		"map":
			return "%s/map/%d/render/0?showLife=true&showPortals=true&showBackgrounds=true" % [API_BASE, entity_id]
	return ""

func get_source_url(category: String, entity_id: int) -> String:
	var source_type: String = SOURCE_TYPES.get(category, "")
	if source_type.is_empty() or entity_id <= 0:
		return "https://mapledb.kr/"
	return "https://mapledb.kr/search.php?q=%d&t=%s" % [entity_id, source_type]

func _on_category_selected(index: int) -> void:
	_load_category(str(_category_select.get_item_metadata(index)))

func _load_category(key: String) -> void:
	if not CATEGORY_ORDER.has(key):
		return
	if _loading:
		_list_request.cancel_request()
	_detail_request.cancel_request()
	_image_request.cancel_request()
	_source_detail_request.cancel_request()
	_source_index_pending = false
	_loading = false
	_category = key
	_selected_id = 0
	_preview.texture = null
	_detail.text = "선택 항목의 상세 정보를 불러오려면 목록을 선택하세요."
	_records = _load_cached_records(key)
	if _records.is_empty():
		_records = _load_sample_records(key)
	_offset = 0
	_filter_records()
	if not _records.is_empty():
		_status.text = "%s · 저장된 %d개 항목을 표시합니다. 원본 전체 목록 갱신 중..." % [CATEGORY_LABELS[key], _records.size()]
	_loading = true
	_records.clear()
	_source_index_pending = true
	var source_error := _list_request.request(get_source_list_url(_category))
	if source_error != OK:
		_source_index_pending = false
		_request_next_page()

func _request_next_page() -> void:
	var url := get_list_url(_category, _offset, PAGE_SIZE)
	if url.is_empty():
		_loading = false
		_status.text = "지원하지 않는 데이터 분류입니다."
		return
	var error := _list_request.request(url)
	if error != OK:
		_loading = false
		_use_cached_or_sample("목록 요청을 시작하지 못했습니다.")

func _on_list_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if not _loading:
		return
	if _source_index_pending:
		_source_index_pending = false
		if result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 300:
			var source_records := extract_source_index_records(body.get_string_from_utf8(), _category)
			if source_records.size() >= _minimum_index_size(_category):
				_records = source_records
				_loading = false
				_save_cached_records(_category, _records)
				_filter_records()
				_status.text = "%s · Mapledb 한국어 인덱스 %d개 로드 완료" % [CATEGORY_LABELS[_category], _records.size()]
				return
		# If the site index is inaccessible, paginated GMS/62 data is the fallback.
		_records.clear()
		_offset = 0
		_request_next_page()
		return
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_loading = false
		_use_cached_or_sample("원본 사이트와 보조 API 응답 실패")
		return

	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	var page := _extract_record_array(parsed)
	if page.is_empty():
		_loading = false
		_save_cached_records(_category, _records)
		_filter_records()
		_status.text = "%s · 전체 %d개 항목 로드 완료" % [CATEGORY_LABELS[_category], _records.size()]
		return

	for record in page:
		if record is Dictionary:
			_records.append(record)
	_offset += page.size()
	_status.text = "%s · %d개 항목 수집 중" % [CATEGORY_LABELS[_category], _records.size()]
	if page.size() >= PAGE_SIZE:
		_request_next_page()
	else:
		_loading = false
		_save_cached_records(_category, _records)
		_filter_records()
		_status.text = "%s · 전체 %d개 항목 로드 완료" % [CATEGORY_LABELS[_category], _records.size()]

func _use_cached_or_sample(reason: String) -> void:
	var cached := _load_cached_records(_category)
	if cached.is_empty():
		cached = _load_sample_records(_category)
	_records = cached
	_filter_records()
	_status.text = "%s · %d개 캐시/샘플 항목 · %s" % [CATEGORY_LABELS[_category], _records.size(), reason]

func _extract_record_array(parsed: Variant) -> Array:
	if parsed is Array:
		return parsed
	if parsed is Dictionary:
		for value in parsed.values():
			if value is Array:
				return value
	return []

func _cache_path(category: String) -> String:
	return "user://mapledb_%s.json" % category

func _load_cached_records(category: String) -> Array:
	var path := _cache_path(category)
	if not FileAccess.file_exists(path):
		return []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Array else []

func _load_sample_records(category: String) -> Array:
	var file := FileAccess.open("res://data/mapledb/samples.json", FileAccess.READ)
	if file == null:
		return []
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		return []
	var samples: Variant = parsed.get(category, [])
	return samples if samples is Array else []

func _save_cached_records(category: String, records: Array) -> void:
	var file := FileAccess.open(_cache_path(category), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(records))

func _filter_records(_submitted_text: String = "") -> void:
	_results.clear()
	var query := _search_field.text.strip_edges().to_lower()
	var shown := 0
	for record in _records:
		if not record is Dictionary:
			continue
		var name := str(_field(record, ["name", "description", "streetname"], "이름 없음"))
		var entity_id := int(_field(record, ["id", "itemid", "npcid", "mobid", "mapid"], 0))
		if not query.is_empty() and not name.to_lower().contains(query) and not str(entity_id).contains(query):
			continue
		_results.add_item("%s   #%d" % [name, entity_id])
		_results.set_item_metadata(_results.item_count - 1, record)
		shown += 1
	if _loading:
		_status.text = "%s · 현재 %d개 수집 · 검색 표시 %d개" % [CATEGORY_LABELS[_category], _records.size(), shown]
	else:
		_status.text = "%s · 검색 결과 %d / 전체 %d개" % [CATEGORY_LABELS[_category], shown, _records.size()]

func _on_result_selected(index: int) -> void:
	var record: Variant = _results.get_item_metadata(index)
	if not record is Dictionary:
		return
	_selected_id = int(_field(record, ["id", "itemid", "npcid", "mobid", "mapid"], 0))
	if _selected_id <= 0:
		_detail.text = "이 항목에는 유효한 ID가 없습니다."
		return
	_source_detail_text = ""
	_api_detail_text = ""
	_detail.text = "%s 상세 데이터를 가져오는 중..." % str(_field(record, ["name"], "선택 항목"))
	_preview.texture = null
	var cached_image_path := "user://mapledb_images/%s_%d.png" % [_category, _selected_id]
	if FileAccess.file_exists(cached_image_path):
		var cached_image := Image.new()
		if cached_image.load(cached_image_path) == OK:
			_preview.texture = ImageTexture.create_from_image(cached_image)
	_detail_request.cancel_request()
	_image_request.cancel_request()
	_source_detail_request.cancel_request()
	_source_detail_request.request(get_source_url(_category, _selected_id))
	var detail_error := _detail_request.request(get_detail_url(_category, _selected_id))
	if detail_error != OK:
		_detail.text = "상세 정보 요청을 시작하지 못했습니다."
	var image_error := _image_request.request(get_image_url(_category, _selected_id))
	if image_error != OK:
		_status.text = "상세 정보는 요청했지만 이미지 요청을 시작하지 못했습니다."

func _on_detail_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_api_detail_text = "GMS/62 상세 API를 사용할 수 없습니다."
		_refresh_detail_output()
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	_api_detail_text = ""
	if parsed is Dictionary and _category == "npc":
		_api_detail_text += "[자동 외형 분류] " + classify_npc(parsed) + "\n\n"
	_api_detail_text += JSON.stringify(parsed, "\t")
	_refresh_detail_output()

func _on_source_detail_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_source_detail_text = "Mapledb 한국어 상세 페이지를 불러오지 못했습니다."
	else:
		_source_detail_text = _html_to_text(body.get_string_from_utf8())
	_refresh_detail_output()

func _refresh_detail_output() -> void:
	var output := ""
	if not _source_detail_text.is_empty():
		output += "=== Mapledb 원문 (한국어) ===\n" + _source_detail_text + "\n\n"
	if not _api_detail_text.is_empty():
		output += "=== 상세 능력치 / 연결 데이터 (GMS 62 API) ===\n" + _api_detail_text
	_detail.text = output
	_detail.scroll_to_line(0)

func _html_to_text(html: String) -> String:
	var clean := html
	var script_regex := RegEx.new()
	script_regex.compile("(?is)<(script|style)[^>]*>.*?</\\1>")
	clean = script_regex.sub(clean, " ", true)
	clean = clean.replace("</h1>", "\n").replace("</h2>", "\n").replace("</h3>", "\n")
	clean = clean.replace("</p>", "\n").replace("</div>", "\n").replace("</li>", "\n")
	clean = clean.replace("<br>", "\n").replace("<br/>", "\n").replace("<br />", "\n")
	var tag_regex := RegEx.new()
	tag_regex.compile("<[^>]*>")
	clean = tag_regex.sub(clean, " ", true)
	for pair in [["&nbsp;", " "], ["&amp;", "&"], ["&quot;", "\""], ["&#39;", "'"], ["&lt;", "<"], ["&gt;", ">"]]:
		clean = clean.replace(pair[0], pair[1])
	return clean.strip_edges()

func extract_source_index_records(html: String, category: String) -> Array:
	var records: Array = []
	var normalized := html.replace("&amp;", "&")
	var expression := RegEx.new()
	var pattern := "(?is)<a[^>]*href\\s*=\\s*[\"'][^\"']*search\\.php\\?q=(\\d+)&t=" + category + "[^\"']*[\"'][^>]*>(.*?)</a>"
	if expression.compile(pattern) != OK:
		return records
	for match_result in expression.search_all(normalized):
		var entity_id := int(match_result.get_string(1))
		var name := _html_to_text(match_result.get_string(2))
		if entity_id <= 0 or name.is_empty():
			continue
		records.append({"id": entity_id, "name": name, "source_url": get_source_url(category, entity_id)})
	return records

func _minimum_index_size(category: String) -> int:
	match category:
		"npc":
			return 700
		"mob":
			return 650
		"item":
			return 3200
		"map":
			return 800
	return 1

func _on_image_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_status.text = "이미지 미리보기를 가져오지 못했습니다. 상세 데이터는 계속 확인할 수 있습니다."
		return
	var image := Image.new()
	var error := image.load_png_from_buffer(body)
	if error != OK:
		_status.text = "이미지 형식을 읽지 못했습니다."
		return
	_preview.texture = ImageTexture.create_from_image(image)
	var directory := DirAccess.open("user://")
	if directory != null and not directory.dir_exists("mapledb_images"):
		directory.make_dir("mapledb_images")
	image.save_png("user://mapledb_images/%s_%d.png" % [_category, _selected_id])

func classify_npc(record: Dictionary) -> String:
	if bool(_field(record, ["iscomponentnpc", "is_component_npc"], false)):
		return "조립형 인간 캐릭터 (장비·신체 파츠 구성)"
	var framebooks: Variant = _field(record, ["framebooks", "animations"], {})
	var animation_names: Array = []
	if framebooks is Dictionary:
		animation_names = framebooks.keys()
	elif framebooks is Array:
		for animation in framebooks:
			if animation is Dictionary:
				animation_names.append(str(_field(animation, ["name"], "")))
	var lower_names: Array = []
	for animation_name in animation_names:
		lower_names.append(str(animation_name).to_lower())
	if lower_names.has("move") or lower_names.has("walk"):
		return "이동 애니메이션 보유형 캐릭터"
	if lower_names.has("stand") or lower_names.has("say"):
		return "정지·대화 애니메이션 보유형 캐릭터"
	return "오브젝트 또는 외형 분류 미확정"

func _field(record: Dictionary, names: Array, default_value: Variant = null) -> Variant:
	for key in record.keys():
		var normalized := str(key).to_lower().replace("_", "")
		for wanted in names:
			if normalized == str(wanted).to_lower().replace("_", ""):
				return record[key]
	return default_value

func _open_source() -> void:
	OS.shell_open(get_source_url(_category, _selected_id))
