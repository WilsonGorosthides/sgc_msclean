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
  late List<String> ordem; // 'cancelar' e 'agendar:<id>', como chegaram
  late List<Map<Symbol, dynamic>> agendados; // argumentos de cada agendamento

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
    ordem = [];
    agendados = [];
    when(() => plugin.initialize(
          settings: any(named: 'settings'),
          onDidReceiveNotificationResponse:
              any(named: 'onDidReceiveNotificationResponse'),
        )).thenAnswer((_) async => true);
    when(() => plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>()).thenReturn(null);
    when(() => plugin.cancelAll()).thenAnswer((_) async => ordem.add('cancelar'));
    when(() => plugin.zonedSchedule(
          id: any(named: 'id'),
          title: any(named: 'title'),
          body: any(named: 'body'),
          scheduledDate: any(named: 'scheduledDate'),
          notificationDetails: any(named: 'notificationDetails'),
          androidScheduleMode: any(named: 'androidScheduleMode'),
          payload: any(named: 'payload'),
        )).thenAnswer((i) async {
      ordem.add('agendar:${i.namedArguments[#id]}');
      agendados.add(i.namedArguments);
    });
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

      // primeiro limpa os antigos, depois agenda cada um
      expect(ordem, ['cancelar', 'agendar:1', 'agendar:2']);

      expect(agendados, hasLength(2));
      for (final (i, esperado) in [
        (0, ('Hoje: 2 atendimentos', seteHoras)),
        (1, ('Cobrar: Ana', dezHoras)),
      ]) {
        final a = agendados[i];
        expect(a[#id], i + 1);
        expect(a[#title], esperado.$1);
        expect(a[#body], 'corpo de ${esperado.$1}');
        expect(a[#payload], chaveDoDia(dia)); // o toque abre este dia
        expect(a[#androidScheduleMode], AndroidScheduleMode.inexactAllowWhileIdle);
        // a hora agendada é o instante do relógio do aparelho (CT-062)
        expect((a[#scheduledDate] as tz.TZDateTime).millisecondsSinceEpoch,
            esperado.$2.millisecondsSinceEpoch);
      }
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
