import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sgc_msclean/models/atendimento.dart';
import 'package:sgc_msclean/models/client_model.dart';
import 'package:sgc_msclean/models/endereco.dart';
import 'package:sgc_msclean/models/item_de_preco.dart';
import 'package:sgc_msclean/services/armazem_local.dart';
import 'package:sgc_msclean/services/espelho_local.dart';
import 'package:sgc_msclean/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// O que o SupabaseService de fato manda ao banco. O cliente do Supabase é o
// de verdade, com um cliente HTTP falso por baixo: o teste enxerga o pedido
// montado pela biblioteca (método, tabela, filtro, corpo e cabeçalhos) sem
// abrir rede e sem tocar em nenhum banco — nem o da proprietária.
//
// Antes, o `supabase_service_test` só conferia chamadas num mock, e os testes
// de tela trocam o service inteiro por um falso. Quebrar de propósito o filtro
// de um delete, a tabela de um update ou o `ignoreDuplicates` do upsert não
// derrubava nenhum teste (revisão de 2026-12-15).

class Pedido {
  Pedido(this.metodo, this.uri, this.cabecalhos, this.corpo);

  final String metodo;
  final Uri uri;
  final Map<String, String> cabecalhos;
  final Object? corpo; // JSON já decodificado, ou nulo

  String get tabela => uri.pathSegments.last;
  Map<String, String> get filtros => uri.queryParameters;
  String get prefer => cabecalhos['prefer'] ?? '';

  @override
  String toString() => '$metodo ${uri.path}?${uri.query} $corpo';
}

class BancoHttpFalso {
  final pedidos = <Pedido>[];
  int status = 204;
  String resposta = '';

  late final cliente = MockClient((req) async {
    pedidos.add(Pedido(
      req.method,
      req.url,
      req.headers.map((k, v) => MapEntry(k.toLowerCase(), v)),
      req.body.isEmpty ? null : jsonDecode(req.body),
    ));
    // o postgrest lê response.request: sem ele, a leitura da resposta falha
    return http.Response(resposta, status,
        request: req, headers: {'content-type': 'application/json'});
  });
}

void main() {
  late BancoHttpFalso banco;
  late ArmazemEmMemoria armazem;
  late SupabaseClient supabase;
  late SupabaseService service;

  setUp(() {
    banco = BancoHttpFalso();
    armazem = ArmazemEmMemoria();
    supabase = SupabaseClient('http://banco.teste', 'chave-falsa',
        httpClient: banco.cliente);
    service = SupabaseService(client: supabase, armazem: armazem);
  });

  tearDown(() async {
    await supabase.dispose();
  });

  // O envio da fila roda sem ser esperado (o formulário não fica preso na
  // rede): espera o pedido chegar ao banco falso.
  Future<void> esperarPedidos(int quantos) async {
    for (var i = 0; i < 200 && banco.pedidos.length < quantos; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  final atendimento = Atendimento(
    id: 'a1',
    data: DateTime(2026, 12, 15),
    periodo: Periodo.tarde,
    hora: '14:30',
    clienteId: 'c1',
    local: 'Rua das Flores, 10',
    valor: 250,
  );

  final cliente = ClientModel(
    id: 'c1',
    nome: 'Ana Souza',
    endereco: const Endereco(logradouro: 'Rua das Flores', numero: '10'),
    telefones: ['67 99999-0000'],
  );

  group('supabase_service_banco_test:', () {
    test('atualizar atendimento: PATCH na tabela atendimentos, só a linha dele',
        () async {
      await service.updateAtendimento(atendimento);

      expect(banco.pedidos, hasLength(1));
      final p = banco.pedidos.single;
      expect(p.metodo, 'PATCH');
      expect(p.tabela, 'atendimentos');
      expect(p.filtros, {'id': 'eq.a1'});
      final corpo = p.corpo as Map<String, dynamic>;
      expect(corpo['periodo'], 'tarde');
      expect(corpo['hora'], '14:30');
      expect(corpo['cliente_id'], 'c1');
      expect(corpo['valor'], 250);
      // feito e pago têm escrita própria: salvar o formulário não os apaga
      expect(corpo.containsKey('feito'), isFalse);
      expect(corpo.containsKey('pago'), isFalse);
    });

    test('atualizar sem origem não cita a coluna; tirar a origem manda nulo',
        () async {
      await service.updateAtendimento(atendimento);
      await service.updateAtendimento(atendimento, limparOrigem: true);

      final semTocar = banco.pedidos.first.corpo as Map<String, dynamic>;
      expect(semTocar.containsKey('origem'), isFalse);
      final tirada = banco.pedidos.last.corpo as Map<String, dynamic>;
      expect(tirada.containsKey('origem'), isTrue);
      expect(tirada['origem'], isNull);
      expect(banco.pedidos.last.filtros, {'id': 'eq.a1'});
    });

    test('excluir atendimento: DELETE só da linha pedida', () async {
      await service.deleteAtendimento('a1');

      final p = banco.pedidos.single;
      expect(p.metodo, 'DELETE');
      expect(p.tabela, 'atendimentos');
      expect(p.filtros, {'id': 'eq.a1'});
    });

    test('marcar pago grava só a coluna pago; marcar feito, só a feito',
        () async {
      await service.marcarConclusao('a1', pago: true);
      await service.marcarConclusao('a1', feito: false);

      expect(banco.pedidos, hasLength(2));
      expect(banco.pedidos[0].metodo, 'PATCH');
      expect(banco.pedidos[0].tabela, 'atendimentos');
      expect(banco.pedidos[0].filtros, {'id': 'eq.a1'});
      expect(banco.pedidos[0].corpo, {'pago': true});
      expect(banco.pedidos[1].corpo, {'feito': false});
    });

    test('marcarFormaDePagamento grava só forma e parcelas', () async {
      await service.marcarFormaDePagamento(
          'a1', FormaDePagamento.credito, parcelas: 3);

      final p = banco.pedidos.single;
      expect(p.metodo, 'PATCH');
      expect(p.tabela, 'atendimentos');
      expect(p.filtros, {'id': 'eq.a1'});
      expect(p.corpo, {'forma_pagamento': 'credito', 'parcelas': 3});
    });

    test('forma que não é crédito não manda parcelas', () async {
      await service.marcarFormaDePagamento(
          'a1', FormaDePagamento.pix, parcelas: 3);

      expect(banco.pedidos.single.corpo,
          {'forma_pagamento': 'pix', 'parcelas': null});
    });

    test('parcelas fora de 1 a 12 não vão ao banco', () async {
      await service.marcarFormaDePagamento(
          'a1', FormaDePagamento.credito, parcelas: 0);
      await service.marcarFormaDePagamento(
          'a1', FormaDePagamento.credito, parcelas: 13);

      expect(banco.pedidos[0].corpo,
          {'forma_pagamento': 'credito', 'parcelas': null});
      expect(banco.pedidos[1].corpo,
          {'forma_pagamento': 'credito', 'parcelas': null});
    });

    test('forma nula zera forma e parcelas', () async {
      await service.marcarFormaDePagamento('a1', null, parcelas: 3);

      expect(banco.pedidos.single.corpo,
          {'forma_pagamento': null, 'parcelas': null});
    });

    test('desmarcar o pago sem forma manda só o pago', () async {
      // as colunas da forma podem nem existir ainda no banco real: sem forma
      // marcada, desmarcar o pago não pode tocar nelas
      await service.marcarConclusao('a1', pago: false);

      expect(banco.pedidos.single.corpo, {'pago': false});
    });

    test('desmarcar o pago com forma zera forma e parcelas', () async {
      await service.marcarConclusao('a1', pago: false, limparForma: true);

      expect(banco.pedidos.single.corpo,
          {'pago': false, 'forma_pagamento': null, 'parcelas': null});
    });

    test('atualizar cliente: PATCH na tabela clientes, só a linha dele',
        () async {
      await service.updateClient(cliente);

      final p = banco.pedidos.single;
      expect(p.metodo, 'PATCH');
      expect(p.tabela, 'clientes');
      expect(p.filtros, {'id': 'eq.c1'});
      final corpo = p.corpo as Map<String, dynamic>;
      expect(corpo['nome'], 'Ana Souza');
      expect(corpo['telefones'], ['67 99999-0000']);
      expect(corpo.containsKey('id'), isFalse);
    });

    test('excluir cliente: DELETE só da linha pedida', () async {
      await service.deleteClient(cliente);

      final p = banco.pedidos.single;
      expect(p.metodo, 'DELETE');
      expect(p.tabela, 'clientes');
      expect(p.filtros, {'id': 'eq.c1'});
    });

    test('cadastrar cliente: POST na tabela clientes, sem id (o banco gera)',
        () async {
      await service.addClient(cliente);

      final p = banco.pedidos.single;
      expect(p.metodo, 'POST');
      expect(p.tabela, 'clientes');
      expect((p.corpo as Map).containsKey('id'), isFalse);
      expect((p.corpo as Map)['nome'], 'Ana Souza');
    });

    test('tabela de preços: inserir, inserir a lista, atualizar e remover',
        () async {
      const item = ItemDePreco(
        id: 'p1',
        nome: 'Higienização sofá 3 lugares',
        unidade: UnidadeDeCobranca.peca,
        valor: 180,
        ordem: 2,
      );

      await service.addPreco(item);
      await service.addPrecos([item, item]);
      await service.updatePreco(item);
      await service.deletePreco('p1');

      expect(banco.pedidos.map((p) => '${p.metodo} ${p.tabela}'),
          ['POST precos', 'POST precos', 'PATCH precos', 'DELETE precos']);
      expect((banco.pedidos[0].corpo as Map)['valor'], 180);
      // a lista sugerida vai num insert só, tudo ou nada
      expect(banco.pedidos[1].corpo, isA<List>());
      expect(banco.pedidos[1].corpo as List, hasLength(2));
      expect(banco.pedidos[2].filtros, {'id': 'eq.p1'});
      expect(banco.pedidos[3].filtros, {'id': 'eq.p1'});
    });

    test(
        'atendimento novo: upsert por id que ignora duplicado, com o id e o '
        'criado_em do aparelho', () async {
      await service.addAtendimento(atendimento);
      await esperarPedidos(1);

      final p = banco.pedidos.single;
      expect(p.metodo, 'POST');
      expect(p.tabela, 'atendimentos');
      expect(p.filtros, {'on_conflict': 'id'});
      // reenviar um item que o banco já gravou (resposta perdida no caminho)
      // não pode duplicar nem sobrescrever (RNF-007)
      expect(p.prefer, contains('resolution=ignore-duplicates'));
      expect(p.prefer, isNot(contains('merge-duplicates')));
      final corpo = p.corpo as Map<String, dynamic>;
      expect(corpo['id'], 'a1');
      expect(corpo['criado_em'], isA<String>());
      expect(corpo['cliente_id'], 'c1');
    });

    test('cliente provisório: upsert por id, com o id gerado no aparelho',
        () async {
      final novo = await service.addClienteProvisorio('Dona Ivete');
      await esperarPedidos(1);

      expect(novo.id, isNotNull);
      final p = banco.pedidos.single;
      expect(p.tabela, 'clientes');
      expect(p.filtros, {'on_conflict': 'id'});
      expect(p.prefer, contains('resolution=ignore-duplicates'));
      final corpo = p.corpo as Map<String, dynamic>;
      expect(corpo['id'], novo.id);
      expect(corpo['nome'], 'Dona Ivete');
    });

    test('banco fora do ar: o atendimento não se perde, fica na fila e avisa',
        () async {
      banco
        ..status = 503
        ..resposta = '{"message":"indisponivel"}';

      await service.addAtendimento(atendimento); // não pode lançar
      await esperarPedidos(1);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(service.conectado.value, isFalse);
      final fila = jsonDecode(armazem.dados[EspelhoLocal.chaveFila]!) as List;
      expect(fila, hasLength(1));
      expect((fila.single as Map)['tabela'], 'atendimentos');
      expect(((fila.single as Map)['linha'] as Map)['id'], 'a1');
    });

    test('banco responde: a fila esvazia e a conexão volta', () async {
      await service.addAtendimento(atendimento);
      await esperarPedidos(1);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(service.conectado.value, isTrue);
      final fila = jsonDecode(armazem.dados[EspelhoLocal.chaveFila]!) as List;
      expect(fila, isEmpty);
    });
  });
}
