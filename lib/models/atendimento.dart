import 'peca.dart';

enum Periodo {
  manha('Manhã'),
  tarde('Tarde');

  const Periodo(this.rotulo);

  final String rotulo;

  // Valor gravado na coluna `periodo` ('manha' | 'tarde').
  static Periodo fromBanco(dynamic valor) =>
      valor == 'tarde' ? Periodo.tarde : Periodo.manha;
}

// Como o cliente pagou (RF-014, #145). O código gravado na coluna
// `forma_pagamento` é o `name`; nulo é "não informado".
enum FormaDePagamento {
  pix('Pix'),
  dinheiro('Dinheiro'),
  debito('Débito'),
  credito('Crédito');

  const FormaDePagamento(this.rotulo);

  final String rotulo;

  // Valor ausente ou desconhecido vira "não informado", sem quebrar a leitura.
  static FormaDePagamento? fromBanco(dynamic valor) {
    for (final f in values) {
      if (f.name == valor) return f;
    }
    return null;
  }
}

// De onde veio o cliente deste atendimento (RF-005). O código é o gravado na
// coluna `origem`; nulo é "não informado".
enum OrigemDoCliente {
  anuncio('anuncio', 'Anúncio'),
  instagram('instagram', 'Instagram'),
  indicacao('indicacao', 'Indicação'),
  jaCliente('ja_cliente', 'Já era cliente');

  const OrigemDoCliente(this.codigo, this.rotulo);

  final String codigo;
  final String rotulo;

  // Valor ausente ou desconhecido vira "não informado", sem quebrar a leitura.
  static OrigemDoCliente? fromBanco(dynamic valor) {
    for (final o in values) {
      if (o.codigo == valor) return o;
    }
    return null;
  }
}

// Rótulo curto do cartão da agenda: "Pix", "Crédito" e "Crédito 3x" (só com
// mais de uma parcela). Nulo quando a forma não foi informada.
String? rotuloDaForma(FormaDePagamento? forma, int? parcelas) {
  if (forma == null) return null;
  if (forma == FormaDePagamento.credito && parcelas != null && parcelas > 1) {
    return '${forma.rotulo} ${parcelas}x';
  }
  return forma.rotulo;
}

// Um atendimento da agenda (RF-010): data, período, hora opcional, cliente e
// as peças do serviço. Só os campos que a agenda exibe; o registro completo
// (RF-005) e os estados de conclusão (RF-014) entram nas suas entregas.
class Atendimento {
  final String? id;
  final DateTime data; // só a data, à meia-noite local
  final Periodo periodo;
  final String? hora; // 'HH:MM'
  final String clienteId;
  final String local;
  final List<Peca> pecas;
  final double? valor;
  final DateTime? criadoEm;

  // Estados de conclusão (RF-014): independentes — um não vale pelo outro.
  final bool feito; // serviço feito
  final bool pago; // cliente pagou

  // Concluído somente com os dois marcados.
  bool get concluido => feito && pago;

  // Forma de pagamento (#145): escrita própria, como as marcas. Parcelas só
  // existem no crédito.
  final FormaDePagamento? forma;
  final int? parcelas;

  // De onde veio o cliente (RF-005); nula = não informado.
  final OrigemDoCliente? origem;

  // Gravado no aparelho e ainda não enviado ao banco (RNF-007, #94). Não é
  // coluna: vem da fila do EspelhoLocal.
  final bool pendente;

  // `limparForma` apaga forma e parcelas (desmarcar o pago).
  Atendimento copyWith({
    bool? feito,
    bool? pago,
    FormaDePagamento? forma,
    int? parcelas,
    bool limparForma = false,
  }) =>
      Atendimento(
        id: id,
        data: data,
        periodo: periodo,
        hora: hora,
        clienteId: clienteId,
        local: local,
        pecas: pecas,
        valor: valor,
        criadoEm: criadoEm,
        feito: feito ?? this.feito,
        pago: pago ?? this.pago,
        forma: limparForma ? null : (forma ?? this.forma),
        // parcelas só existem no crédito: trocar de forma não herda as antigas
        parcelas: limparForma
            ? null
            : (forma != null && forma != FormaDePagamento.credito)
                ? null
                : (parcelas ?? this.parcelas),
        origem: origem,
        pendente: pendente,
      );

  Atendimento({
    this.id,
    required this.data,
    required this.periodo,
    this.hora,
    required this.clienteId,
    this.local = '',
    this.pecas = const [],
    this.valor,
    this.criadoEm,
    this.feito = false,
    this.pago = false,
    this.forma,
    this.parcelas,
    this.origem,
    this.pendente = false,
  });

  factory Atendimento.fromMap(Map<String, dynamic> map,
      {bool pendente = false}) {
    final data = DateTime.parse(map['data'].toString());
    final hora = map['hora']?.toString();
    final valor = map['valor'];
    final criadoEm = map['criado_em']?.toString();
    return Atendimento(
      id: map['id']?.toString(),
      data: DateTime(data.year, data.month, data.day),
      periodo: Periodo.fromBanco(map['periodo']),
      // a coluna `time` volta como HH:MM:SS; a agenda só usa HH:MM
      hora: (hora == null || hora.isEmpty)
          ? null
          : hora.substring(0, hora.length < 5 ? hora.length : 5),
      clienteId: map['cliente_id'].toString(),
      local: (map['local'] ?? '').toString(),
      pecas: _lerPecas(map['pecas']),
      valor: valor is num ? valor.toDouble() : null,
      criadoEm: criadoEm == null ? null : DateTime.tryParse(criadoEm),
      feito: map['feito'] == true,
      pago: map['pago'] == true,
      forma: FormaDePagamento.fromBanco(map['forma_pagamento']),
      parcelas: map['parcelas'] is num ? (map['parcelas'] as num).toInt() : null,
      origem: OrigemDoCliente.fromBanco(map['origem']),
      pendente: pendente,
    );
  }

  // Mapa para escrita no banco; sem id (gerado pelo Supabase), sem criado_em
  // (default now() na tabela) e sem feito/pago/forma: as marcas têm escrita
  // própria (marcarConclusao, marcarFormaDePagamento), para salvar o
  // formulário não apagar uma marca. A origem só vai quando informada: sem
  // ela, o app não cita a coluna (tirar a origem é o `limparOrigem` do
  // updateAtendimento).
  Map<String, dynamic> toMap() => {
        'data': '${data.year}-${_dois(data.month)}-${_dois(data.day)}',
        'periodo': periodo.name,
        'hora': hora,
        'cliente_id': clienteId,
        'local': local,
        'pecas': pecas.map((p) => p.toMap()).toList(),
        'valor': valor,
        if (origem != null) 'origem': origem!.codigo,
      };

  static String _dois(int n) => n.toString().padLeft(2, '0');

  static List<Peca> _lerPecas(dynamic valor) {
    if (valor is! List) return const [];
    return valor
        .whereType<Map>()
        .map((p) => Peca.fromMap(p.cast<String, dynamic>()))
        .toList();
  }
}
