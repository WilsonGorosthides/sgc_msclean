import 'package:flutter/material.dart';

import '../models/atendimento.dart';
import '../theme/app_spacing.dart';

// O que a folha devolve: a forma e, no crédito, as parcelas (1 a 12).
typedef EscolhaDeForma = ({FormaDePagamento forma, int? parcelas});

// Folha "Como pagou?" (RF-014, #145): aparece depois de marcar o "Pago" e se
// dispensa sem perder o pago. Devolve nulo quando dispensada. Pix, dinheiro e
// débito fecham na hora; o crédito pede as parcelas e a confirmação.
Future<EscolhaDeForma?> mostrarFolhaFormaDePagamento(
  BuildContext context, {
  FormaDePagamento? atual,
  int? parcelasAtuais,
}) {
  return showModalBottomSheet<EscolhaDeForma>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _Folha(atual: atual, parcelasAtuais: parcelasAtuais),
  );
}

class _Folha extends StatefulWidget {
  const _Folha({this.atual, this.parcelasAtuais});

  final FormaDePagamento? atual;
  final int? parcelasAtuais;

  @override
  State<_Folha> createState() => _FolhaState();
}

class _FolhaState extends State<_Folha> {
  static const _maximoDeParcelas = 12;

  late FormaDePagamento? _escolhida = widget.atual;
  late int _parcelas = (widget.parcelasAtuais ?? 1).clamp(1, _maximoDeParcelas);

  void _escolher(FormaDePagamento forma) {
    if (forma == FormaDePagamento.credito) {
      setState(() => _escolhida = forma);
      return;
    }
    Navigator.of(context).pop((forma: forma, parcelas: null));
  }

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;
    final credito = _escolhida == FormaDePagamento.credito;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // sem isto a folha encolhe até a largura das opções e alarga
            // quando as parcelas aparecem
            const SizedBox(width: double.infinity),
            Text('Como pagou?', style: textos.titleMedium),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final forma in FormaDePagamento.values)
                  ChoiceChip(
                    key: Key('forma_${forma.name}'),
                    label: Text(forma.rotulo),
                    selected: _escolhida == forma,
                    onSelected: (_) => _escolher(forma),
                  ),
              ],
            ),
            if (credito) ...[
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Text('Parcelas', style: textos.bodyMedium),
                  const Spacer(),
                  IconButton(
                    key: const Key('parcelas_menos'),
                    icon: const Icon(Icons.remove_circle_outline),
                    tooltip: 'Menos uma parcela',
                    onPressed: _parcelas > 1
                        ? () => setState(() => _parcelas--)
                        : null,
                  ),
                  Text('${_parcelas}x', style: textos.titleMedium),
                  IconButton(
                    key: const Key('parcelas_mais'),
                    icon: const Icon(Icons.add_circle_outline),
                    tooltip: 'Mais uma parcela',
                    onPressed: _parcelas < _maximoDeParcelas
                        ? () => setState(() => _parcelas++)
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              FilledButton(
                key: const Key('forma_confirmar'),
                onPressed: () => Navigator.of(context)
                    .pop((forma: FormaDePagamento.credito, parcelas: _parcelas)),
                child: const Text('Confirmar'),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            TextButton(
              key: const Key('forma_agora_nao'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Agora não'),
            ),
          ],
        ),
      ),
    );
  }
}
