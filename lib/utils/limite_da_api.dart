// Limite de linhas da API do Supabase ("Max rows", #112).
//
// A primeira leitura da `.stream()` é um select sem paginação, sujeito ao
// "Max rows" do painel (padrão 1000). O painel está em 20000 desde
// 2026-11-17, mas, se o projeto for recriado, o limite volta a 1000 e a lista
// para ali sem erro (docs/arquitetura.md §10). Lista que para num múltiplo
// exato de 1000 é o sinal: a tela avisa em vez de esconder clientes.
const linhasPorPaginaDaApi = 1000;

bool listaPodeTerSidoCortada(int linhas) =>
    linhas > 0 && linhas % linhasPorPaginaDaApi == 0;
