import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sgc_msclean/screens/folha_forma_de_pagamento.dart';

// Folha "Como pagou?" (RF-014, #145) na largura de um celular.
void main() {
  testWidgets('a folha ocupa a largura toda, com e sem as parcelas',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => mostrarFolhaFormaDePagamento(context),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    Rect folha() => tester.getRect(find
        .descendant(
            of: find.byType(BottomSheet), matching: find.byType(Material))
        .first);
    expect(folha().width, 400);
    final titulo = tester.getTopLeft(find.text('Como pagou?')).dx;

    // escolher o crédito não pode fazer a folha alargar nem o título andar
    await tester.tap(find.byKey(const Key('forma_credito')));
    await tester.pumpAndSettle();
    expect(folha().width, 400);
    expect(tester.getTopLeft(find.text('Como pagou?')).dx, titulo);
  });
}
