/// Offline sample data so the phone app can be opened without the Pi.
library;

const dummyStillAsset = 'assets/dummy_still.jpg';

class DummyRecordingFile {
  const DummyRecordingFile({required this.name, required this.kind});

  final String name;
  final String kind;
}

class DummyRecording {
  DummyRecording({
    required this.name,
    required this.created,
    required this.updated,
    required this.files,
  });

  String name;
  final String created;
  String updated;
  final List<DummyRecordingFile> files;
}

class DummyLogEvent {
  const DummyLogEvent({
    required this.timestamp,
    required this.eventType,
    required this.summary,
  });

  final String timestamp;
  final String eventType;
  final String summary;
}

class DummyHealthPart {
  const DummyHealthPart({
    required this.name,
    required this.ok,
    required this.detail,
  });

  final String name;
  final bool ok;
  final String detail;
}

List<DummyRecording> dummyRecordings() => [
  DummyRecording(
    name: '20261228_161204',
    created: '2026-12-28 16:12',
    updated: '2026-12-28 16:18',
    files: const [
      DummyRecordingFile(name: 'camera.avi', kind: 'video'),
      DummyRecordingFile(name: 'mic.wav', kind: 'audio'),
      DummyRecordingFile(name: 'logs.jsonl', kind: 'logs'),
      DummyRecordingFile(name: 'still.jpg', kind: 'still'),
    ],
  ),
  DummyRecording(
    name: 'backyard_session',
    created: '2026-12-27 11:04',
    updated: '2026-12-28 09:41',
    files: const [
      DummyRecordingFile(name: 'camera.avi', kind: 'video'),
      DummyRecordingFile(name: 'mic.wav', kind: 'audio'),
      DummyRecordingFile(name: 'logs.jsonl', kind: 'logs'),
      DummyRecordingFile(name: 'still.jpg', kind: 'still'),
    ],
  ),
  DummyRecording(
    name: 'bench_check',
    created: '2026-12-26 19:22',
    updated: '2026-12-26 19:30',
    files: const [
      DummyRecordingFile(name: 'camera.avi', kind: 'video'),
      DummyRecordingFile(name: 'mic.wav', kind: 'audio'),
      DummyRecordingFile(name: 'logs.jsonl', kind: 'logs'),
      DummyRecordingFile(name: 'still.jpg', kind: 'still'),
    ],
  ),
];

const dummyLogs = <DummyLogEvent>[
  DummyLogEvent(
    timestamp: '2026-12-28 16:18:02',
    eventType: 'round_win',
    summary: 'Win: peanuts. Dispensed 1 peanut.',
  ),
  DummyLogEvent(
    timestamp: '2026-12-28 16:17:11',
    eventType: 'dispense',
    summary: 'Dispensed blueberries. Stock left: 8.',
  ),
  DummyLogEvent(
    timestamp: '2026-12-28 16:16:40',
    eventType: 'round_lose',
    summary: 'No winning line.',
  ),
  DummyLogEvent(
    timestamp: '2026-12-28 16:15:58',
    eventType: 'locked_press',
    summary: 'Button press while a round was playing.',
  ),
  DummyLogEvent(
    timestamp: '2026-12-28 16:14:20',
    eventType: 'round_win',
    summary: 'Win: grapes and mealworms.',
  ),
  DummyLogEvent(
    timestamp: '2026-12-28 16:12:05',
    eventType: 'session_start',
    summary: 'Session started. 10 rolls left.',
  ),
];

const dummyHealth = <DummyHealthPart>[
  DummyHealthPart(name: 'display', ok: true, detail: 'Idle screen ready'),
  DummyHealthPart(name: 'speaker', ok: true, detail: 'MAX98357A cue path'),
  DummyHealthPart(name: 'button', ok: true, detail: 'GPIO 17 idle'),
  DummyHealthPart(name: 'camera', ok: true, detail: 'Dummy still available'),
  DummyHealthPart(name: 'mic', ok: true, detail: 'USB mic present'),
  DummyHealthPart(
    name: 'servo',
    ok: false,
    detail: 'Dummy fault: mealworm gate did not return',
  ),
];

const dummyTemperatureC = 46.2;
const dummyFreeMemoryMb = 218;
