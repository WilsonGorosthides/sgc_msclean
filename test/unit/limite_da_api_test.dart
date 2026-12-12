import 'package:flutter_test/flutter_test.dart';
import 'package:sgc_msclean/utils/limite_da_api.dart';

// Limite de linhas da API do Supabase (#112): a primeira leitura da stream é
// um select sem paginação; com o "Max rows" de volta ao padrão, a lista para
// num múltiplo de 1000 sem erro nenhum.
void main() {
  group('limite_da_api_test:', () {
    test('lista que para num múltiplo de 1000 pode ter sido cortada', () {
      expect(listaPodeTerSidoCortada(1000), isTrue);
      expect(listaPodeTerSidoCortada(20000), isTrue);
    });

    test('lista vazia ou fora do múltiplo não é cortada', () {
      expect(listaPodeTerSidoCortada(0), isFalse);
      expect(listaPodeTerSidoCortada(999), isFalse);
      expect(listaPodeTerSidoCortada(4371), isFalse);
    });
  });
}
