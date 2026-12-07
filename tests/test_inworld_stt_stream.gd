extends TestCase


class Socket:
	extends RefCounted

	var handshake_headers := PackedStringArray()
	var url := ""
	var messages: Array[Dictionary] = []
	var chunks: Array[PackedByteArray] = []
	var packets: Array[PackedByteArray] = []
	var state := WebSocketPeer.STATE_CONNECTING
	var code := 1000
	var transcript := "Где мэлаун?"
	var finalize := true
	var closed := false

	func connect_to_url(target: String) -> int:
		url = target
		return OK

	func poll() -> void:
		if state == WebSocketPeer.STATE_CONNECTING:
			state = WebSocketPeer.STATE_OPEN

	func get_ready_state() -> int:
		return state

	func get_close_code() -> int:
		return code

	func get_available_packet_count() -> int:
		return packets.size()

	func get_packet() -> PackedByteArray:
		return packets.pop_front()

	func get_current_outbound_buffered_amount() -> int:
		return 0

	func send(pcm: PackedByteArray, mode: int) -> int:
		if mode != WebSocketPeer.WRITE_MODE_BINARY:
			return ERR_INVALID_PARAMETER
		chunks.append(pcm)
		return OK

	func send_text(raw: String) -> int:
		var message: Dictionary = JSON.parse_string(raw)
		messages.append(message)
		if message.has("closeStream") and finalize:
			enqueue_transcript(transcript, true)
			enqueue_transcript(transcript, true)
			packets.append('{"result":{"usage":{"transcribedAudioMs":560}}}'.to_utf8_buffer())
			state = WebSocketPeer.STATE_CLOSED
		return OK

	func enqueue_transcript(value: String, final: bool) -> void:
		packets.append(JSON.stringify({"result": {"transcription": {"transcript": value, "isFinal": final}}}).to_utf8_buffer())

	func close() -> void:
		closed = true
		state = WebSocketPeer.STATE_CLOSED


func test_binary_pcm_finalization_and_usage() -> void:
	var socket := Socket.new()
	var stream := InworldSttStream.new(socket, "fixture-basic", {"modelId": InworldStt.MODEL}, "fixture-ws")
	var pcm := VoiceAudio.tone(8000, 3400)
	stream.push(pcm)
	assert_eq(socket.url, "wss://api.inworld.ai/stt/v1/transcribe:streamBidirectional")
	assert_eq(socket.handshake_headers, PackedStringArray(["Authorization: Basic fixture-basic"]))
	assert_eq(socket.messages, [{"audioProtocol": "BINARY", "transcribeConfig": {"modelId": InworldStt.MODEL}}])
	assert_eq(socket.chunks.size(), 5)
	socket.enqueue_transcript("Этот текст промежуточный", false)
	stream.poll()
	assert_eq(stream.result().text, "")
	assert_false(stream.done)
	stream.finish()
	stream.poll()
	assert_true(stream.done)
	assert_eq(stream.error, "")
	assert_eq(stream.result().text, "Где мэлаун?")
	assert_eq(stream.result().usage.transcribedAudioMs, 560.0)
	assert_eq(socket.messages.size(), 2)
	assert_eq(socket.messages.back(), {"closeStream": {}})
	var reconstructed := PackedByteArray()
	for chunk in socket.chunks:
		reconstructed.append_array(chunk)
	assert_eq(reconstructed, pcm)


func test_timeout_and_cancel_never_promote_partial() -> void:
	var socket := Socket.new()
	socket.finalize = false
	var stream := InworldSttStream.new(socket, "fixture-basic", {}, "fixture-timeout")
	stream.push(VoiceAudio.tone(3200, 3400))
	socket.enqueue_transcript("Промежуточный текст", false)
	stream.finish()
	stream._final_until = Time.get_ticks_msec() - 1
	stream.poll()
	assert_true(stream.done)
	assert_eq(stream.error, "timeout")
	assert_eq(stream.result().text, "")
	assert_true(socket.closed)
	var cancelled := Socket.new()
	var pending := InworldSttStream.new(cancelled, "fixture-basic", {}, "fixture-cancel")
	pending.push(VoiceAudio.tone(3200, 3400))
	pending.cancel()
	assert_eq(pending.error, "cancelled")
	assert_true(cancelled.closed)
	assert_eq(cancelled.messages.size(), 1)
