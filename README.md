# GestUpSystem Prestador

Aplicativo Flutter para Android voltado a prestadores de serviço, oficinas,
assistência técnica, manutenção, instalação, pequenas empresas e autônomos.

## Rodar o app

```bash
flutter pub get
flutter run
```

Para gerar um APK debug:

```bash
flutter build apk --debug
```

## Ícone do app

Substitua o arquivo placeholder por um PNG quadrado, preferencialmente
1024x1024 px:

```text
assets/icon/app_icon.png
```

Depois gere os ícones Android:

```bash
dart run flutter_launcher_icons
```

## Configuração externa

Firebase:
- Coloque `google-services.json` em `android/app/`.
- Ative Firebase Authentication com e-mail/senha e Google.
- Ative Firebase Storage para backup em nuvem por usuário.
- Configure SHA-1/SHA-256 do app no Firebase para Google Sign-In.

Google Play Billing:
- Crie os produtos no Play Console:
  - `gestupsystem_prestador_pro_mensal`
  - `gestupsystem_prestador_premium_mensal`
  - `gestupsystem_prestador_pro_anual`
  - `gestupsystem_prestador_premium_anual`
- Publique uma versão de teste para validar compras reais.

## Arquitetura

- `lib/models`: modelos de domínio.
- `lib/database`: banco SQLite local e migrações.
- `lib/repositories`: repositório central de dados.
- `lib/services`: autenticação, seed, PDF, anexos, backup e planos.
- `lib/screens`: telas e formulários.
- `lib/widgets`: componentes reutilizáveis.
- `lib/utils`: constantes, formatação e abertura de telefone/mapas/links.
