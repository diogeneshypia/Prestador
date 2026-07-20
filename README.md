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

Package Android definitivo:
- `br.com.gestupsystem.prestador`

Servidor GestUpSystem:
- Cadastro, login, recuperação, assinatura e backup usam o backend próprio:
  `https://gestupsystemapi.fly.dev`.
- Credenciais são configuradas somente por `fly secrets`.
- Não coloque Access Token do Mercado Pago ou senhas SMTP dentro do APK.

Assinaturas:
- O backend cria a assinatura no Mercado Pago e vincula o pagamento à conta.
- Webhooks confirmam e atualizam automaticamente o plano.
- Consulte `README_MERCADO_PAGO.md` para configuração e operação.

## Arquitetura

- `lib/models`: modelos de domínio.
- `lib/database`: banco SQLite local e migrações.
- `lib/repositories`: repositório central de dados.
- `lib/services`: autenticação, seed, PDF, anexos, backup e planos.
- `lib/screens`: telas e formulários.
- `lib/widgets`: componentes reutilizáveis.
- `lib/utils`: constantes, formatação e abertura de telefone/mapas/links.
