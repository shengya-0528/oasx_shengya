import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:oasx/modules/home/controllers/dashboard_controller.dart';
import 'package:oasx/modules/home/models/config_model.dart';
import 'package:oasx/modules/home/widgets/task_status_panel.dart';
import 'package:oasx/service/script_service.dart';
import 'package:oasx/service/websocket_service.dart';
import 'package:oasx/translation/i18n.dart';

class _Storage implements HomeDashboardStorage {
  final data = <String, dynamic>{};
  @override
  dynamic read(String key) => data[key];
  @override
  void write(String key, dynamic value) => data[key] = value;
}

class _Scripts extends ScriptService {
  @override
  // No production subscriptions in tests.
  // ignore: must_call_super
  Future<void> onInit() async {}
  @override
  Future<void> onClose() async {}
}

class _OfflineDashboard extends HomeDashboardController {
  _OfflineDashboard(HomeDashboardStorage storage) : super(storage: storage);
  @override
  // ignore: must_call_super
  void onInit() {}
  @override
  // ignore: must_call_super
  void onClose() {}
}

const _failedSchedule = {
  'schedule': {
    'running': <String, dynamic>{},
    'pending': <dynamic>[],
    'waiting': <dynamic>[],
    'failed': <dynamic>[
      {
        'name': 'ZFailedTaskShow',
        'next_run': '2026-12-06 17:45:19',
        'enabled': true,
      },
      {
        'name': 'ZDisabledTaskHide',
        'next_run': '2026-12-06 17:36:34',
        'enabled': false,
      },
    ],
    'enables': {'ZFailedTaskShow': true, 'ZDisabledTaskHide': false},
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final temp = Directory.systemTemp.createTempSync('oasx-failed-task-');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => temp.path,
  );

  setUpAll(() async {
    await GetStorage('GetStorage', temp.path).initStorage;
    await GetStorage().write('temporaryDirectory', temp.path);
  });

  late ScriptService scripts;
  late HomeDashboardController dashboard;

  setUp(() {
    Get.testMode = true;
    Get.put(WebSocketService());
    scripts = Get.put<ScriptService>(_Scripts());
    dashboard = Get.put<HomeDashboardController>(
      _OfflineDashboard(_Storage()),
    );
    scripts.addScriptModel('oas1');
  });

  tearDown(() => Get.reset());

  test('wsListener keeps enabled failed tasks and drops disabled ones', () {
    scripts.wsListener(jsonEncode(_failedSchedule), 'oas1');
    final model = scripts.scriptModelMap['oas1']!;

    expect(
      model.failedTaskList.map((t) => t.taskName.value),
      ['ZFailedTaskShow'],
    );
    expect(model.enabledTasks['ZFailedTaskShow'], isTrue);
    expect(model.enabledTasks['ZDisabledTaskHide'], isFalse);
    expect(dashboard.enabledTaskNamesFor(model), contains('ZFailedTaskShow'));
    expect(dashboard.enabledTaskNamesFor(model), isNot(contains('ZDisabledTaskHide')));
  });

  test('wsListener tolerates missing failed bucket on older backends', () {
    final payload = {
      'schedule': {
        'running': <String, dynamic>{},
        'pending': <dynamic>[],
        'waiting': <dynamic>[],
      },
    };
    scripts.wsListener(jsonEncode(payload), 'oas1');
    expect(scripts.scriptModelMap['oas1']!.failedTaskList, isEmpty);
  });

  testWidgets('failed task is visible in the overview task list', (tester) async {
    scripts.wsListener(jsonEncode(_failedSchedule), 'oas1');
    final model = scripts.scriptModelMap['oas1']!;

    await tester.pumpWidget(
      GetMaterialApp(
        translations: Messages(),
        locale: const Locale('zh', 'CN'),
        theme: ThemeData(colorSchemeSeed: const Color(0xff6750a4)),
        home: Scaffold(
          body: SizedBox(
            width: 420,
            height: 300,
            child: TaskStatusPanel(
              controller: dashboard,
              scriptModel: model,
              compact: true,
              canQuickScheduleTask: (_) => true,
              onSetNextRun: (_, __) async {},
              onQuickRun: (_) async {},
              onQuickWait: (_, __) async {},
              onEditTask: (_) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ZFailedTaskShow'), findsOneWidget);
    expect(find.text('ZDisabledTaskHide'), findsNothing);
    expect(find.byTooltip('失败重试'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
