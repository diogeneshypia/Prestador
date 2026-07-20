# Widgets Android

Os atalhos internos do dashboard já cobrem calculadora, novo orçamento,
nova OS, cliente, visita, agenda, estoque, despesas e relatórios.

Widgets nativos na tela inicial do Android ficaram fora desta rodada para não
introduzir código Kotlin, receivers e sincronização paralela com o SQLite pouco
antes do build de publicação. A implementação futura recomendada é:

1. Adicionar `home_widget` e configurar um `AppWidgetProvider`.
2. Expor atalhos por deep links para calculadora, nova OS e agenda do dia.
3. Publicar somente contadores agregados, sem dados pessoais de clientes.
4. Atualizar o widget após alterações em OS, agenda ou financeiro.
5. Validar Android 12 ou superior, modo escuro e restauração após reinício.

Até essa integração, nenhum componente Android extra ou permissão adicional é
necessário.
