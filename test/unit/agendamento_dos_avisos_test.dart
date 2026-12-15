import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sgc_msclean/services/avisos_do_aparelho.dart';
import 'package:sgc_msclean/utils/agenda.dart';
import 'package:sgc_msclean/utils/avisos.dart';
import 'package:timezone/timezone.dart' as tz;

// O que o app pede ao Android (RF-015, CT-060 a CT-065): a regra de quais
// avisos existem já é testada em avisos_test; aqui, a entrega. O plugin de
// notificações é falso e a plataforma é declarada Android: nada chega a um
// aparelho. Antes, só `instanteDoAviso` tinha teste; trocar os avisos sem
// cancelar os antigos (aviso órfão de atendimento apagado) passava no CI.

class PluginFalso extends Mock implements FlutterLocalNotificationsPlugin {}

Aviso aviso(int id, String titulo, DateTime quando, DateTime dia) => Aviso(
      id: id,
      tipo: TipoAviso.dia,
      quando: quando,
      dia: dia,
      titulo: titulo,
      corpo: 'corpo de $titulo',
    );

void main() {
  late PluginFalso plugin;
  late AvisosDoAparelho avisos;

  final dia = DateTime(2026, 12, 16);
  final seteHoras = DateTime(2026, 12, 16, 7);
  final dezHoras = DateTime(2026, 12, 19, 10);

  setUpAll(() {
    registerFallbackValue(const InitializationSettings());
    registerFallbackValue(const NotificationDetails());
    registerFallbackValue(AndroidScheduleMode.inexactAllowWhileIdle);
    registerFallbackValue(tz.TZDateTime.utc(2026));
  });

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    plugin = PluginFalso();
    when(() => plugin.initialize(
          settings: any(named: 'settings'),
          onDidReceiveNotificationResponse:
              any(named: 'onDidReceiveNotificationResponse'),
        )).thenAnswer((_) async => true);
    when(() => plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>()).thenReturn(null);
    when(() => plugin.cancelAll()).thenAnswer((_) async {});
    when(() => plugin.zonedSchedule(
          id: any(named: 'id'),
          title: any(named: 'title'),
          body: any(named: 'body'),
          scheduledDate: any(named: 'scheduledDate'),
          notificationDetails: any(named: 'notificationDetails'),
          androidScheduleMode: any(named: 'androidScheduleMode'),
          payload: any(named: 'payload'),
        )).thenAnswer((_) async {});
    avisos = AvisosDoAparelho.comPlugin(plugin);
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('agendamento_dos_avisos_test:', () {
    test('cancela os avisos antigos e agenda cada um, com hora, texto e dia',
        () async {
      await avisos.substituir([
        aviso(1, 'Hoje: 2 atendimentos', seteHoras, dia),
        aviso(2, 'Cobrar: Ana', dezHoras, DateTime(2026, 12, 16)),
      ]);

      verifyInOrder([
        () => plugin.cancelAll(),
        () => plugin.zonedSchedule(
              id: 1,
              title: 'Hoje: 2 atendimentos',
              body: 'corpo de Hoje: 2 atendimentos',
              scheduledDate: any(named: 'scheduledDate'),
              notificationDetails: any(named: 'notificationDetails'),
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              payload: chaveDoDia(dia),
            ),
        () => plugin.zonedSchedule(
              id: 2,
              title: 'Cobrar: Ana',
              body: 'corpo de Cobrar: Ana',
              scheduledDate: any(named: 'scheduledDate'),
              notificationDetails: any(named: 'notificationDetails'),
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              payload: chaveDoDia(dia),
            ),
      ]);

      // a hora agendada é o instante do relógio do aparelho (CT-062)
      final datas = verify(() => plugin.zonedSchedule(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: captureAny(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          )).captured.cast<tz.TZDateTime>();
      expect(datas.map((d) => d.millisecondsSinceEpoch),
          [seteHoras.millisecondsSinceEpoch, dezHoras.millisecondsSinceEpoch]);
    });

    test('a mesma lista outra vez não refaz nada', () async {
      final lista = [aviso(1, 'Hoje: 1 atendimento', seteHoras, dia)];
      await avisos.substituir(lista);
      await avisos.substituir([...lista]);

      verify(() => plugin.cancelAll()).called(1);
      verify(() => plugin.zonedSchedule(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          )).called(1);
    });

    test('atendimento apagado: a lista nova cancela o aviso que sobrava',
        () async {
      await avisos.substituir([aviso(1, 'Hoje: 1 atendimento', seteHoras, dia)]);
      await avisos.substituir(const []);

      verify(() => plugin.cancelAll()).called(2);
      verify(() => plugin.zonedSchedule(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            payload: any(named: 'payload'),
          )).called(1); // só o da primeira lista
    });

    test('fora do Android não agenda nem cancela nada', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final fora = AvisosDoAparelho.comPlugin(plugin);

      await fora.substituir([aviso(1, 'Hoje: 1 atendimento', seteHoras, dia)]);

      verifyNever(() => plugin.cancelAll());
      verifyNever(() => plugin.initialize(
            settings: any(named: 'settings'),
            onDidReceiveNotificationResponse:
                any(named: 'onDidReceiveNotificationResponse'),
          ));
    });
  });
}
