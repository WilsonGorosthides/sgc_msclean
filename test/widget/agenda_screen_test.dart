import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sgc_msclean/models/atendimento.dart';
import 'package:sgc_msclean/models/client_model.dart';
import 'package:sgc_msclean/models/item_de_preco.dart';
import 'package:sgc_msclean/screens/agenda_screen.dart';
import 'package:sgc_msclean/screens/atendimento_form_screen.dart';
import 'package:sgc_msclean/services/avisos_do_aparelho.dart';
import 'package:sgc_msclean/utils/avisos.dart';

import '../mocks/mock_supabase_client.dart';

// Agendador falso dos avisos no celular (RF-015): guarda cada substituição e
// deixa o teste simular o toque num aviso e a abertura do app por um aviso.
class AvisosFalsos implements AgendadorDeAvisos {
  final substituicoes = <List<Aviso>>[];
  final toques = StreamController<DateTime>.broadcast();
  DateTime? abertura;

  @override
  Future<void> substituir(List<Aviso> avisos) async => substituicoes.add(avisos);

  @override
  Stream<DateTime> get diasTocados => toques.stream;

  @override
  Future<DateTime?> diaDeAbertura() async => abertura;
}

// Testes de widget da AgendaScreen (RF-010). O "hoje" é injetado: quarta-feira,
// 11/11/2026 — a semana corrente vai de domingo 08/11 a sábado 14/11.
void main() {
  late MockSupabaseService service;
  final hoje = DateTime(2026, 11, 11);

  ClientModel cliente(String id, String nome) =>
      ClientModel(id: id, nome: nome, telefones: const ['11 90000-0000']);

  final clientes = [
    cliente('1', 'Ana Souza'),
    cliente('2', 'Bruno Lima'),
    cliente('3', 'Carla Dias'),
    cliente('4', 'Dani Reis'),
    cliente('5', 'Eva Costa'),
  ];

  var ordem = 0;
  Atendimento at(String id, DateTime data, Periodo periodo, String clienteId,
      {String? hora}) {
    ordem++;
    return Atendimento(
      id: id,
      data: data,
      periodo: periodo,
      hora: hora,
      clienteId: clienteId,
      criadoEm: DateTime(2026, 11, 1, 8, ordem),
    );
  }

  setUpAll(() {
    registerFallbackValue(FormaDePagamento.pix);
    registerFallbackValue(Atendimento(
      data: DateTime(2026),
      periodo: Periodo.manha,
      clienteId: '',
    ));
  });

  // Estado de conexão do service (RNF-007, #94): no ar por padrão.
  late ValueNotifier<bool> conectado;
  late AvisosFalsos avisos;

  setUp(() {
    service = MockSupabaseService();
    avisos = AvisosFalsos();
    ordem = 0;
    conectado = ValueNotifier(true);
    when(() => service.conectado).thenReturn(conectado);
    when(() => service.getClientsStream())
        .thenAnswer((_) => Stream.value(clientes));
    // o formulário de atendimento lê a tabela de preços (RF-013, #124)
    when(() => service.getPrecosStream())
        .thenAnswer((_) => Stream.value(const []));
  });

  Future<void> bombear(WidgetTester tester, List<Atendimento> atendimentos,
      {DateTime? agora, Future<void> Function(String)? abrirMaps}) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    when(() => service.getAtendimentosStream())
        .thenAnswer((_) => Stream.value(atendimentos));
    await tester.pumpWidget(MaterialApp(
      home: AgendaScreen(
          service: service,
          agora: () => agora ?? hoje,
          avisos: avisos,
          abrirLocalNoMaps: abrirMaps),
    ));
    await tester.pump();
  }

  Future<void> tocar(WidgetTester tester, String chave) async {
    await tester.tap(find.byKey(Key(chave)));
    await tester.pump();
  }

  String dataSelecionada(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('data_selecionada'))).data!;

  String textoDe(WidgetTester tester, String chave) =>
      tester.widget<Text>(find.byKey(Key(chave))).data!;

  group('agenda_screen_test:', () {
    testWidgets('abre no dia de hoje e mostra só os atendimentos de hoje',
        (tester) async {
      await bombear(tester, [
        at('a', hoje, Periodo.manha, '1'),
        at('b', DateTime(2026, 11, 12), Periodo.manha, '2'),
      ]);

      expect(find.text('Hoje'), findsOneWidget);
      expect(dataSelecionada(tester), 'quarta-feira, 11 de novembro de 2026');
      expect(find.text('Ana Souza'), findsOneWidget);
      expect(find.text('Bruno Lima'), findsNothing);
    });

    testWidgets('agrupa por período e ordena por hora, sem hora depois',
        (tester) async {
      await bombear(tester, [
        // fora da ordem de exibição de propósito; sem1 é registrado antes de sem2
        at('tarde', hoje, Periodo.tarde, '5'),
        at('sem1', hoje, Periodo.manha, '3'),
        at('dez', hoje, Periodo.manha, '2', hora: '10:00'),
        at('sem2', hoje, Periodo.manha, '4'),
        at('oito', hoje, Periodo.manha, '1', hora: '08:00'),
      ]);

      double topo(String texto) => tester.getTopLeft(find.text(texto)).dy;

      expect(topo('Manhã'), lessThan(topo('Tarde')));
      expect(topo('Ana Souza'), lessThan(topo('Bruno Lima'))); // 08:00, 10:00
      expect(topo('Bruno Lima'), lessThan(topo('Carla Dias'))); // com hora
      expect(topo('Carla Dias'), lessThan(topo('Dani Reis'))); // por registro
      expect(topo('Dani Reis'), lessThan(topo('Eva Costa'))); // manhã < tarde
    });

    testWidgets('cartão exibe a hora, ou "sem hora", e o local', (tester) async {
      await bombear(tester, [
        Atendimento(
          id: 'a',
          data: hoje,
          periodo: Periodo.manha,
          hora: '09:00',
          clienteId: '1',
          local: 'Rua das Garças, 570',
        ),
        at('b', hoje, Periodo.manha, '2'),
      ]);

      expect(find.text('09:00'), findsOneWidget);
      expect(find.text('sem hora'), findsOneWidget);
      expect(find.text('Rua das Garças, 570'), findsOneWidget);
    });

    // CT-108 (RF-009, #88): o Local do atendimento abre no Google Maps.
    testWidgets('cartão com local mostra o mapa e abre o local sem abrir a edição',
        (tester) async {
      final abertos = <String>[];
      await bombear(tester, [
        Atendimento(
          id: 'a',
          data: hoje,
          periodo: Periodo.manha,
          clienteId: '1',
          local: 'Rua das Flores, 10 - Centro',
        ),
      ], abrirMaps: (local) async => abertos.add(local));

      await tocar(tester, 'abrir_maps_a');
      await tester.pumpAndSettle();

      expect(abertos, ['Rua das Flores, 10 - Centro']);
      expect(find.byType(AtendimentoFormScreen), findsNothing);
    });

    testWidgets('cartão sem local não mostra o mapa', (tester) async {
      await bombear(tester, [at('b', hoje, Periodo.manha, '2')],
          abrirMaps: (_) async {});

      expect(find.byKey(const Key('atendimento_b')), findsOneWidget);
      expect(find.byKey(const Key('abrir_maps_b')), findsNothing);
    });

    testWidgets('cada período exibe quantos atendimentos tem', (tester) async {
      await bombear(tester, [
        at('1', hoje, Periodo.manha, '1'),
        at('2', hoje, Periodo.manha, '2'),
        at('3', hoje, Periodo.manha, '3'),
        at('4', hoje, Periodo.tarde, '4'),
      ]);

      expect(textoDe(tester, 'contagem_periodo_manha'), '3');
      expect(textoDe(tester, 'contagem_periodo_tarde'), '1');
    });

    testWidgets('navega para outro dia tocando na faixa da semana',
        (tester) async {
      await bombear(tester, [
        at('a', hoje, Periodo.manha, '1'),
        at('b', DateTime(2026, 11, 12), Periodo.manha, '2'),
      ]);

      await tocar(tester, 'dia_2026-11-12');

      expect(dataSelecionada(tester), 'quinta-feira, 12 de novembro de 2026');
      expect(find.text('Bruno Lima'), findsOneWidget);
      expect(find.text('Ana Souza'), findsNothing);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('dia sem atendimento exibe a mensagem', (tester) async {
      await bombear(tester, [
        at('b', DateTime(2026, 11, 12), Periodo.manha, '2'),
      ]);

      expect(find.text('Nenhum atendimento neste dia.'), findsOneWidget);
      expect(find.byKey(const Key('periodo_manha')), findsNothing);
      expect(find.byKey(const Key('periodo_tarde')), findsNothing);
    });

    testWidgets('dias com atendimento têm marca; os vazios não',
        (tester) async {
      await bombear(tester, [
        at('a', DateTime(2026, 11, 9), Periodo.manha, '1'),
        at('b', DateTime(2026, 11, 13), Periodo.tarde, '2'),
      ]);

      expect(find.byKey(const Key('contagem_2026-11-09')), findsOneWidget);
      expect(find.byKey(const Key('contagem_2026-11-13')), findsOneWidget);
      expect(find.byKey(const Key('contagem_2026-11-10')), findsNothing);
      expect(find.byKey(const Key('contagem_2026-11-11')), findsNothing);
    });

    testWidgets('faixa mostra domingo a sábado com a quantidade por dia',
        (tester) async {
      await bombear(tester, [
        at('a', DateTime(2026, 11, 9), Periodo.manha, '1'),
        at('b', DateTime(2026, 11, 9), Periodo.tarde, '2'),
        at('c', DateTime(2026, 11, 17), Periodo.manha, '3'),
      ]);

      for (var dia = 8; dia <= 14; dia++) {
        expect(find.byKey(Key('dia_2026-11-${dia.toString().padLeft(2, '0')}')),
            findsOneWidget);
      }
      expect(find.byKey(const Key('dia_2026-11-07')), findsNothing);
      expect(find.byKey(const Key('dia_2026-11-15')), findsNothing);
      expect(textoDe(tester, 'contagem_2026-11-09'), '2');
    });

    testWidgets('avança e retrocede a semana', (tester) async {
      await bombear(tester, [
        at('a', DateTime(2026, 11, 9), Periodo.manha, '1'),
        at('c', DateTime(2026, 11, 17), Periodo.manha, '3'),
      ]);

      await tocar(tester, 'semana_proxima');

      expect(find.byKey(const Key('dia_2026-11-15')), findsOneWidget);
      expect(find.byKey(const Key('dia_2026-11-21')), findsOneWidget);
      expect(find.byKey(const Key('dia_2026-11-14')), findsNothing);
      expect(textoDe(tester, 'contagem_2026-11-17'), '1');
      // a seleção vai para o domingo da semana de destino (issue #87)
      expect(dataSelecionada(tester), 'domingo, 15 de novembro de 2026');

      await tocar(tester, 'semana_anterior');
      // de volta à semana corrente, a seleção cai em hoje
      expect(dataSelecionada(tester), 'quarta-feira, 11 de novembro de 2026');
      await tocar(tester, 'semana_anterior');
      expect(dataSelecionada(tester), 'domingo, 1 de novembro de 2026');

      expect(find.byKey(const Key('dia_2026-11-01')), findsOneWidget);
      expect(find.byKey(const Key('dia_2026-11-07')), findsOneWidget);
      expect(find.byKey(const Key('dia_2026-11-08')), findsNothing);
    });

    testWidgets('abre o mês com um toque e navega entre meses', (tester) async {
      await bombear(tester, [
        at('a', DateTime(2026, 11, 9), Periodo.manha, '1'),
        at('b', DateTime(2026, 11, 9), Periodo.tarde, '2'),
        at('c', DateTime(2026, 12, 3), Periodo.manha, '3'),
      ]);

      await tocar(tester, 'abrir_mes');

      expect(textoDe(tester, 'titulo_mes'), 'novembro de 2026');
      expect(textoDe(tester, 'mes_contagem_2026-11-09'), '2');
      expect(find.byKey(const Key('mes_contagem_2026-11-10')), findsNothing);
      expect(find.byKey(const Key('mes_dia_2026-11-30')), findsOneWidget);

      await tocar(tester, 'mes_proximo');
      expect(textoDe(tester, 'titulo_mes'), 'dezembro de 2026');
      expect(textoDe(tester, 'mes_contagem_2026-12-03'), '1');

      await tocar(tester, 'mes_anterior');
      await tocar(tester, 'mes_anterior');
      expect(textoDe(tester, 'titulo_mes'), 'outubro de 2026');
    });

    testWidgets('tocar num dia do mês seleciona e volta à visão do dia',
        (tester) async {
      await bombear(tester, [
        at('d', DateTime(2026, 11, 24), Periodo.tarde, '4'),
      ]);

      await tocar(tester, 'abrir_mes');
      await tocar(tester, 'mes_dia_2026-11-24');

      expect(find.byKey(const Key('titulo_mes')), findsNothing);
      expect(dataSelecionada(tester), 'terça-feira, 24 de novembro de 2026');
      expect(find.text('Dani Reis'), findsOneWidget);
      expect(find.byKey(const Key('dia_2026-11-22')), findsOneWidget);
      expect(find.byKey(const Key('dia_2026-11-28')), findsOneWidget);
    });

    testWidgets('hoje tem marca própria na semana e no mês', (tester) async {
      await bombear(tester, []);

      expect(find.byKey(const Key('marca_hoje')), findsOneWidget);

      await tocar(tester, 'abrir_mes');

      expect(find.byKey(const Key('mes_marca_hoje')), findsOneWidget);
    });

    testWidgets('atalho volta a hoje a partir de outro mês', (tester) async {
      await bombear(tester, []);
      expect(find.byKey(const Key('voltar_hoje')), findsNothing);

      await tocar(tester, 'abrir_mes');
      await tocar(tester, 'mes_proximo');
      await tocar(tester, 'mes_dia_2026-12-15');

      expect(dataSelecionada(tester), 'terça-feira, 15 de dezembro de 2026');
      expect(find.byKey(const Key('marca_hoje')), findsNothing);
      expect(find.byKey(const Key('voltar_hoje')), findsOneWidget);

      await tocar(tester, 'voltar_hoje');

      expect(dataSelecionada(tester), 'quarta-feira, 11 de novembro de 2026');
      expect(find.text('Hoje'), findsOneWidget);
      expect(find.byKey(const Key('voltar_hoje')), findsNothing);
    });

    testWidgets('lista de clientes abre pela agenda e volta ao mesmo dia',
        (tester) async {
      await bombear(tester, []);
      await tocar(tester, 'dia_2026-11-13');

      await tocar(tester, 'abrir_clientes');
      await tester.pump();
      await tester.pump();

      expect(find.text('MSClean - Clientes'), findsOneWidget);
      expect(find.text('Ana Souza'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('MSClean - Clientes'), findsNothing);
      expect(dataSelecionada(tester), 'sexta-feira, 13 de novembro de 2026');
    });

    // CT-081 (RF-013, #123): a tabela de preços abre pela barra da agenda.
    testWidgets('ícone da barra abre a tabela de preços', (tester) async {
      when(() => service.getPrecosStream()).thenAnswer((_) => Stream.value(
          const [
            ItemDePreco(
                id: 'p1',
                nome: 'Higienização sofá 3 lugares',
                unidade: UnidadeDeCobranca.peca,
                valor: 180),
          ]));
      await bombear(tester, []);

      await tocar(tester, 'abrir_precos');
      await tester.pumpAndSettle();

      expect(find.text('Tabela de preços'), findsOneWidget);
      expect(find.text('Higienização sofá 3 lugares'), findsOneWidget);
    });

    testWidgets(
        'novo atendimento parte do dia selecionado e, salvo, consta no período',
        (tester) async {
      await bombear(tester, []);
      await tocar(tester, 'dia_2026-11-13');

      await tocar(tester, 'novo_atendimento');
      await tester.pumpAndSettle();

      // CT-040: a data vem do dia selecionado, sem campo para digitá-la
      expect(find.byType(AtendimentoFormScreen), findsOneWidget);
      expect(textoDe(tester, 'data_atendimento'),
          'sexta-feira, 13 de novembro de 2026');
      expect(find.byKey(const Key('campo_data')), findsNothing);

      final salvo = Atendimento(
        id: 'novo',
        data: DateTime(2026, 11, 13),
        periodo: Periodo.tarde,
        clienteId: '4',
      );
      when(() => service.addAtendimento(any())).thenAnswer((_) async {});
      // a agenda renova a stream ao voltar do formulário (issue #57)
      when(() => service.getAtendimentosStream())
          .thenAnswer((_) => Stream.value([salvo]));

      await tocar(tester, 'escolher_cliente_4');
      await tocar(tester, 'escolher_tarde');
      await tocar(tester, 'botao_salvar');
      await tester.pumpAndSettle();

      final gravado =
          verify(() => service.addAtendimento(captureAny())).captured.single
              as Atendimento;
      expect(gravado.data, DateTime(2026, 11, 13));
      expect(gravado.periodo, Periodo.tarde);
      expect(gravado.clienteId, '4');

      // CT-048: de volta à agenda, no mesmo dia, o cartão está na Tarde
      expect(find.byType(AtendimentoFormScreen), findsNothing);
      expect(dataSelecionada(tester), 'sexta-feira, 13 de novembro de 2026');
      expect(find.byKey(const Key('periodo_tarde')), findsOneWidget);
      expect(find.text('Dani Reis'), findsOneWidget);
    });

    testWidgets('tocar no cartão abre a edição e a hora alterada é atualizada',
        (tester) async {
      await bombear(tester, [
        at('a', hoje, Periodo.manha, '1', hora: '09:00'),
      ]);

      await tocar(tester, 'atendimento_a');
      await tester.pumpAndSettle();

      expect(find.text('Editar atendimento'), findsOneWidget);
      expect(find.text('Ana Souza'), findsOneWidget);
      final campoHora =
          tester.widget<TextFormField>(find.byKey(const Key('campo_hora')));
      expect(campoHora.controller!.text, '09:00');

      when(() => service.updateAtendimento(any())).thenAnswer((_) async {});
      await tester.enterText(find.byKey(const Key('campo_hora')), '10:30');
      await tocar(tester, 'botao_salvar');
      await tester.pumpAndSettle();

      final gravado =
          verify(() => service.updateAtendimento(captureAny())).captured.single
              as Atendimento;
      expect(gravado.id, 'a');
      expect(gravado.hora, '10:30');
      expect(gravado.clienteId, '1');
      verifyNever(() => service.addAtendimento(any()));
    });

    // ---- RF-014: marcas de serviço feito e cliente pagou ----

    Finder marcada(String chave) => find.descendant(
        of: find.byKey(Key(chave)), matching: find.byIcon(Icons.check_circle));

    Atendimento marcado(String id, String clienteId,
            {bool feito = false, bool pago = false}) =>
        Atendimento(
          id: id,
          data: hoje,
          periodo: Periodo.manha,
          clienteId: clienteId,
          feito: feito,
          pago: pago,
        );

    void aceitarMarcas() {
      when(() => service.marcarConclusao(any(),
          feito: any(named: 'feito'),
          pago: any(named: 'pago'))).thenAnswer((_) async {});
      when(() => service.marcarConclusao(any(),
          pago: any(named: 'pago'),
          limparForma: any(named: 'limparForma'))).thenAnswer((_) async {});
    }

    testWidgets(
        'marcar serviço feito não abre o formulário e não marca o pago',
        (tester) async {
      aceitarMarcas();
      await bombear(tester, [marcado('a', '1')]);
      expect(marcada('feito_a'), findsNothing);

      await tocar(tester, 'feito_a');
      await tester.pump();

      verify(() => service.marcarConclusao('a', feito: true)).called(1);
      expect(marcada('feito_a'), findsOneWidget);
      expect(marcada('pago_a'), findsNothing);
      expect(find.byKey(const Key('concluido_a')), findsNothing);
      expect(find.byType(AtendimentoFormScreen), findsNothing);
    });

    testWidgets('desmarcar o pago desliga só ele', (tester) async {
      aceitarMarcas();
      await bombear(tester, [marcado('a', '1', feito: true, pago: true)]);
      expect(find.byKey(const Key('concluido_a')), findsOneWidget);

      await tocar(tester, 'pago_a');
      await tester.pump();

      verify(() => service.marcarConclusao('a', pago: false)).called(1);
      expect(marcada('pago_a'), findsNothing);
      expect(marcada('feito_a'), findsOneWidget);
      expect(find.byKey(const Key('concluido_a')), findsNothing);
    });

    testWidgets('cartão distingue nada marcado, um dos dois e concluído',
        (tester) async {
      await bombear(tester, [
        marcado('n', '1'),
        marcado('u', '2', feito: true),
        marcado('c', '3', feito: true, pago: true),
      ]);

      expect(marcada('feito_n'), findsNothing);
      expect(marcada('pago_n'), findsNothing);
      expect(find.byKey(const Key('concluido_n')), findsNothing);

      expect(marcada('feito_u'), findsOneWidget);
      expect(marcada('pago_u'), findsNothing);
      expect(find.byKey(const Key('concluido_u')), findsNothing);

      expect(marcada('feito_c'), findsOneWidget);
      expect(marcada('pago_c'), findsOneWidget);
      expect(find.byKey(const Key('concluido_c')), findsOneWidget);
    });

    testWidgets('falha ao marcar desfaz a marca e avisa', (tester) async {
      when(() => service.marcarConclusao(any(),
          feito: any(named: 'feito'),
          pago: any(named: 'pago'))).thenThrow(Exception('rede'));
      await bombear(tester, [marcado('a', '1')]);

      await tocar(tester, 'feito_a');
      await tester.pump();

      expect(marcada('feito_a'), findsNothing);
      expect(find.text('Não foi possível marcar. Tente novamente.'),
          findsOneWidget);
    });

    // ---- RF-014: forma de pagamento (#145, parte a1) ----

    void aceitarForma() {
      aceitarMarcas();
      when(() => service.marcarFormaDePagamento(any(), any(),
          parcelas: any(named: 'parcelas'))).thenAnswer((_) async {});
    }

    testWidgets('marcar o pago grava só o pago e abre a folha de forma',
        (tester) async {
      aceitarForma();
      await bombear(tester, [marcado('a', '1')]);

      await tocar(tester, 'pago_a');
      await tester.pumpAndSettle();

      verify(() => service.marcarConclusao('a', pago: true)).called(1);
      expect(marcada('pago_a'), findsOneWidget);
      expect(find.byKey(const Key('forma_pix')), findsOneWidget);
      expect(find.byKey(const Key('forma_agora_nao')), findsOneWidget);
    });

    testWidgets('dispensar a folha mantém o pago e não grava forma',
        (tester) async {
      aceitarForma();
      await bombear(tester, [marcado('a', '1')]);

      await tocar(tester, 'pago_a');
      await tester.pumpAndSettle();
      await tocar(tester, 'forma_agora_nao');
      await tester.pumpAndSettle();

      verifyNever(() => service.marcarFormaDePagamento(any(), any(),
          parcelas: any(named: 'parcelas')));
      expect(marcada('pago_a'), findsOneWidget);
      expect(find.byKey(const Key('forma_a')), findsNothing);
    });

    testWidgets('escolher Pix grava e aparece no cartão', (tester) async {
      aceitarForma();
      await bombear(tester, [marcado('a', '1')]);

      await tocar(tester, 'pago_a');
      await tester.pumpAndSettle();
      await tocar(tester, 'forma_pix');
      await tester.pumpAndSettle();

      verify(() => service.marcarFormaDePagamento(
          'a', FormaDePagamento.pix, parcelas: null)).called(1);
      expect(find.byKey(const Key('forma_a')), findsOneWidget);
      expect(find.text('Pix'), findsOneWidget);
    });

    testWidgets('crédito pede as parcelas e o cartão mostra Crédito 3x',
        (tester) async {
      aceitarForma();
      await bombear(tester, [marcado('a', '1')]);

      await tocar(tester, 'pago_a');
      await tester.pumpAndSettle();
      await tocar(tester, 'forma_credito');
      await tocar(tester, 'parcelas_mais');
      await tocar(tester, 'parcelas_mais');
      await tocar(tester, 'forma_confirmar');
      await tester.pumpAndSettle();

      verify(() => service.marcarFormaDePagamento(
          'a', FormaDePagamento.credito, parcelas: 3)).called(1);
      expect(find.text('Crédito 3x'), findsOneWidget);
    });

    testWidgets('a forma fica na linha do valor, sem disputar com Concluído',
        (tester) async {
      await bombear(tester, [
        Atendimento(
          id: 'a',
          data: hoje,
          periodo: Periodo.manha,
          clienteId: '1',
          valor: 250,
          feito: true,
          pago: true,
          forma: FormaDePagamento.credito,
          parcelas: 12,
        ),
      ]);

      final forma = tester.getRect(find.byKey(const Key('forma_a')));
      final pago = tester.getRect(find.byKey(const Key('pago_a')));
      expect(forma.bottom, lessThanOrEqualTo(pago.top));
      expect(find.byKey(const Key('concluido_a')), findsOneWidget);
    });

    testWidgets('desmarcar o pago tira o rótulo da forma', (tester) async {
      aceitarForma();
      await bombear(tester, [
        Atendimento(
          id: 'a',
          data: hoje,
          periodo: Periodo.manha,
          clienteId: '1',
          pago: true,
          forma: FormaDePagamento.pix,
        ),
      ]);
      expect(find.byKey(const Key('forma_a')), findsOneWidget);

      await tocar(tester, 'pago_a');
      await tester.pumpAndSettle();

      verify(() => service.marcarConclusao('a', pago: false, limparForma: true))
          .called(1);
      expect(find.byKey(const Key('forma_a')), findsNothing);
      expect(find.byKey(const Key('forma_pix')), findsNothing);
    });

    testWidgets('desmarcar o pago sem forma não pede para limpar a forma',
        (tester) async {
      aceitarForma();
      await bombear(tester, [marcado('a', '1', pago: true)]);

      await tocar(tester, 'pago_a');
      await tester.pumpAndSettle();

      verify(() => service.marcarConclusao('a', pago: false)).called(1);
      verifyNever(() => service.marcarConclusao(any(),
          pago: any(named: 'pago'), limparForma: true));
    });

    testWidgets(
        'a lista mudou com a folha aberta: a forma entra sem desfazer o resto',
        (tester) async {
      aceitarForma();
      final lista = StreamController<List<Atendimento>>();
      addTearDown(lista.close);
      when(() => service.getAtendimentosStream())
          .thenAnswer((_) => lista.stream);
      await tester.pumpWidget(MaterialApp(
        home: AgendaScreen(service: service, agora: () => hoje, avisos: avisos),
      ));
      Atendimento com(String hora, {bool pago = false}) => Atendimento(
            id: 'a',
            data: hoje,
            periodo: Periodo.manha,
            hora: hora,
            clienteId: '1',
            pago: pago,
          );
      lista.add([com('09:00')]);
      await tester.pump();

      await tocar(tester, 'pago_a');
      await tester.pumpAndSettle();
      // com a folha aberta, o atendimento muda por outro caminho (realtime)
      lista.add([com('10:30', pago: true)]);
      await tester.pump();
      await tocar(tester, 'forma_pix');
      await tester.pumpAndSettle();

      expect(find.text('Pix'), findsOneWidget);
      expect(find.textContaining('10:30'), findsOneWidget);
      expect(find.textContaining('09:00'), findsNothing);
    });

    testWidgets('pago em atendimento aguardando envio só avisa, sem folha',
        (tester) async {
      aceitarForma();
      await bombear(tester, [
        Atendimento(
          id: 'p',
          data: hoje,
          periodo: Periodo.manha,
          clienteId: '1',
          pendente: true,
        ),
      ]);

      await tocar(tester, 'pago_p');
      await tester.pumpAndSettle();

      verifyNever(() => service.marcarConclusao(any(),
          feito: any(named: 'feito'), pago: any(named: 'pago')));
      expect(find.byKey(const Key('forma_pix')), findsNothing);
    });

    testWidgets(
        'falha ao gravar a forma mantém o pago, avisa e volta a não informado',
        (tester) async {
      aceitarMarcas();
      when(() => service.marcarFormaDePagamento(any(), any(),
          parcelas: any(named: 'parcelas'))).thenThrow(Exception('rede'));
      await bombear(tester, [marcado('a', '1')]);

      await tocar(tester, 'pago_a');
      await tester.pumpAndSettle();
      await tocar(tester, 'forma_pix');
      await tester.pumpAndSettle();

      expect(find.text('Não foi possível salvar a forma de pagamento.'),
          findsOneWidget);
      expect(marcada('pago_a'), findsOneWidget);
      expect(find.byKey(const Key('forma_a')), findsNothing);
    });

    // ---- RNF-007: anotar sem internet ----

    testWidgets('sem conexão mostra o aviso na agenda', (tester) async {
      await bombear(tester, [at('a', hoje, Periodo.manha, '1')]);
      expect(find.byKey(const Key('aviso_sem_conexao')), findsNothing);

      conectado.value = false;
      await tester.pump();

      expect(find.byKey(const Key('aviso_sem_conexao')), findsOneWidget);
      // a agenda guardada continua à vista
      expect(find.text('Ana Souza'), findsOneWidget);
    });

    Atendimento pendente(String id, String clienteId) => Atendimento(
          id: id,
          data: hoje,
          periodo: Periodo.manha,
          clienteId: clienteId,
          pendente: true,
        );

    testWidgets('atendimento aguardando envio aparece marcado',
        (tester) async {
      await bombear(tester, [
        pendente('p', '1'),
        at('a', hoje, Periodo.tarde, '2'),
      ]);

      expect(find.byKey(const Key('pendente_p')), findsOneWidget);
      expect(find.text('aguardando envio'), findsOneWidget);
      expect(find.byKey(const Key('pendente_a')), findsNothing);
    });

    testWidgets('atendimento aguardando envio não abre o formulário nem marca',
        (tester) async {
      aceitarMarcas();
      await bombear(tester, [pendente('p', '1')]);

      await tester.tap(find.text('Ana Souza'));
      await tester.pumpAndSettle();
      expect(find.byType(AtendimentoFormScreen), findsNothing);

      await tocar(tester, 'feito_p');
      await tester.pump();
      verifyNever(() => service.marcarConclusao(any(),
          feito: any(named: 'feito'), pago: any(named: 'pago')));
      expect(marcada('feito_p'), findsNothing);
      expect(find.text('Ainda aguardando envio: dá para mudar depois que for enviado.'), findsWidgets);
    });

    // ---- RF-015: avisos no celular ----

    testWidgets('a agenda refaz os avisos a cada nova lista de atendimentos',
        (tester) async {
      final lista = StreamController<List<Atendimento>>();
      addTearDown(lista.close);
      when(() => service.getAtendimentosStream())
          .thenAnswer((_) => lista.stream);
      await tester.pumpWidget(MaterialApp(
        home: AgendaScreen(service: service, agora: () => hoje, avisos: avisos),
      ));

      final quinta = DateTime(2026, 11, 12);
      lista.add([at('a', quinta, Periodo.manha, '1')]);
      await tester.pump();
      final vespera = avisos.substituicoes.last
          .where((a) => a.tipo == TipoAviso.vespera)
          .single;
      expect(vespera.dia, quinta);
      expect(vespera.corpo, contains('Ana Souza'));

      // o atendimento saiu da agenda: o aviso sai junto
      lista.add([]);
      await tester.pump();
      expect(avisos.substituicoes.last, isEmpty);
    });

    testWidgets('salvo com outro dia, a agenda vai para o dia novo',
        (tester) async {
      when(() => service.updateAtendimento(any())).thenAnswer((_) async {});
      await bombear(tester, [at('a', hoje, Periodo.manha, '1')]);

      await tester.tap(find.text('Ana Souza'));
      await tester.pumpAndSettle();
      await tocar(tester, 'data_atendimento');
      await tester.pumpAndSettle();
      await tester.tap(find.text('20').last);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tocar(tester, 'botao_salvar');
      await tester.pumpAndSettle();

      expect(find.byType(AtendimentoFormScreen), findsNothing);
      expect(dataSelecionada(tester), 'sexta-feira, 20 de novembro de 2026');
    });

    testWidgets('tocar num aviso abre o dia dele', (tester) async {
      await bombear(tester, [at('a', DateTime(2026, 11, 20), Periodo.manha, '1')]);

      avisos.toques.add(DateTime(2026, 11, 20));
      await tester.pump();

      expect(dataSelecionada(tester), 'sexta-feira, 20 de novembro de 2026');
      expect(find.text('Ana Souza'), findsOneWidget);
    });

    testWidgets('aberta por um aviso, a agenda começa no dia dele',
        (tester) async {
      avisos.abertura = DateTime(2026, 11, 20);
      await bombear(tester, [at('a', DateTime(2026, 11, 20), Periodo.manha, '1')]);
      await tester.pump();

      expect(dataSelecionada(tester), 'sexta-feira, 20 de novembro de 2026');
    });
  });
}
