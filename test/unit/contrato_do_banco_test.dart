import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sgc_msclean/models/atendimento.dart';
import 'package:sgc_msclean/models/client_model.dart';
import 'package:sgc_msclean/models/item_de_preco.dart';

// Contrato entre o que o app grava e o schema do banco (docs/arquitetura.md
// §4). Os testes do service usam um cliente falso; sem este, renomear uma
// coluna ou acrescentar uma peça só no app passava no CI e quebrava no
// celular da proprietária. O schema vem de um retrato versionado
// (test/fixtures/esquema_do_banco.json): o teste nunca abre conexão.
//
// Quando o schema mudar no painel, o PR atualiza o retrato; se esquecer,
// quem muda o app sem o banco (ou o contrário) é pego aqui.

class Coluna {
  Coluna(this.nome, List<dynamic> d)
      : aceitaNulo = d[1] as bool,
        temDefault = d[2] as bool,
        valores = (d[3] as List?)?.cast<String>();

  final String nome;
  final bool aceitaNulo;
  final bool temDefault;
  final List<String>? valores; // check do banco, quando há

  bool get obrigatoria => !aceitaNulo && !temDefault;
}

Map<String, Coluna> tabela(Map<String, dynamic> esquema, String nome) => {
      for (final e in (esquema[nome] as Map<String, dynamic>).entries)
        e.key: Coluna(e.key, e.value as List<dynamic>),
    };

void main() {
  final esquema = jsonDecode(
          File('test/fixtures/esquema_do_banco.json').readAsStringSync())
      as Map<String, dynamic>;
  final clientes = tabela(esquema, 'clientes');
  final atendimentos = tabela(esquema, 'atendimentos');
  final precos = tabela(esquema, 'precos');

  // Confere um mapa de escrita contra uma tabela: nenhuma chave inventada e
  // nenhuma coluna obrigatória faltando.
  void confere(String tab, Map<String, Coluna> colunas,
      Map<String, dynamic> escrito) {
    final inventadas = escrito.keys.where((k) => !colunas.containsKey(k));
    expect(inventadas, isEmpty,
        reason: 'o app grava coluna que não existe em $tab');
    final faltando = colunas.values
        .where((c) => c.obrigatoria && !escrito.containsKey(c.nome))
        .map((c) => c.nome);
    expect(faltando, isEmpty,
        reason: 'coluna obrigatória de $tab que o app não grava');
  }

  group('contrato_do_banco_test:', () {
    test('atendimento: o que o app grava existe e cobre o obrigatório', () {
      final minimo = Atendimento(
        data: DateTime(2026, 12, 15),
        periodo: Periodo.manha,
        clienteId: 'c1',
      );
      // id e criado_em nascem no aparelho (fila do RNF-007)
      confere('atendimentos', atendimentos,
          {'id': 'x', 'criado_em': 'x', ...minimo.toMap()});
    });

    test('cliente: o que o app grava existe e cobre o obrigatório', () {
      confere('clientes', clientes,
          {'id': 'x', ...ClientModel(nome: 'Ana', telefones: []).toMap()});
      confere('clientes', clientes,
          ClientModel(nome: 'Ana', telefones: ['67 99999-0000']).toMap());
    });

    test('tabela de preços: o que o app grava existe e cobre o obrigatório',
        () {
      const item = ItemDePreco(nome: 'Higienização', unidade: UnidadeDeCobranca.peca);
      confere('precos', precos, item.toMap());
    });

    test('as marcas feito e pago são colunas do atendimento, sem exigir valor',
        () {
      for (final c in ['feito', 'pago']) {
        expect(atendimentos.containsKey(c), isTrue, reason: c);
        expect(atendimentos[c]!.aceitaNulo || atendimentos[c]!.temDefault,
            isTrue,
            reason: '$c precisa ter default: o atendimento nasce sem as marcas');
      }
    });

    test('colunas de ordenação das streams existem', () {
      expect(clientes.containsKey('nome'), isTrue);
      expect(atendimentos.containsKey('data'), isTrue);
      expect(precos.containsKey('ordem'), isTrue);
    });

    test('valores do app e do check do banco são os mesmos conjuntos', () {
      Set<String> codigos(Iterable<String?> v) => v.whereType<String>().toSet();

      expect(codigos(Periodo.values.map((p) => p.name)),
          atendimentos['periodo']!.valores!.toSet(),
          reason: 'periodo');
      expect(codigos(UnidadeDeCobranca.values.map((u) => u.codigo)),
          precos['unidade']!.valores!.toSet(),
          reason: 'unidade');
      expect(codigos(Familia.values.map((f) => f.codigo)),
          precos['peca']!.valores!.toSet(),
          reason: 'peca (outros não tem código: é o item avulso)');
      expect(codigos(TipoDeServico.values.map((s) => s.codigo)),
          precos['servico']!.valores!.toSet(),
          reason: 'servico');
      expect(codigos(Categoria.values.map((c) => c.codigo)),
          precos['categoria']!.valores!.toSet(),
          reason: 'categoria');
    });

    test('origem do cliente: o app e o check do banco são os mesmos conjuntos',
        () {
      expect(atendimentos.containsKey('origem'), isTrue);
      expect(atendimentos['origem']!.aceitaNulo, isTrue);
      expect(OrigemDoCliente.values.map((o) => o.codigo).toSet(),
          atendimentos['origem']!.valores!.toSet());
      confere('atendimentos', atendimentos, {
        'id': 'x',
        'criado_em': 'x',
        ...Atendimento(
          data: DateTime(2026, 12, 23),
          periodo: Periodo.manha,
          clienteId: 'c1',
          origem: OrigemDoCliente.anuncio,
        ).toMap(),
      });
    });

    test('forma de pagamento: o app e o check do banco são os mesmos conjuntos',
        () {
      expect(atendimentos.containsKey('forma_pagamento'), isTrue);
      expect(atendimentos.containsKey('parcelas'), isTrue);
      expect(atendimentos['forma_pagamento']!.aceitaNulo, isTrue);
      expect(atendimentos['parcelas']!.aceitaNulo, isTrue);
      expect(FormaDePagamento.values.map((f) => f.name).toSet(),
          atendimentos['forma_pagamento']!.valores!.toSet());
    });
  });
}
