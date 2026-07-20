# Mercado Pago no GestUpSystem Prestador

O aplicativo usa o backend `https://gestupsystemapi.fly.dev` para criar e
confirmar assinaturas. Nenhuma credencial do Mercado Pago fica no APK.

## Planos

- Pro Mensal: R$ 29,00/mês
- Premium Mensal: R$ 49,00/mês
- Pro Anual: R$ 299,00/ano
- Premium Anual: R$ 499,00/ano

O backend cria assinaturas pendentes com valor e periodicidade definidos por
plano. Isso permite incluir uma referência segura da conta GestUpSystem no
checkout e confirmar automaticamente o usuário correto pelo Webhook.

## Secrets obrigatórios

```powershell
fly secrets set MERCADO_PAGO_ACCESS_TOKEN="APP_USR-..." --app gestupsystemapi
fly secrets set MERCADO_PAGO_WEBHOOK_SECRET="..." --app gestupsystemapi
```

Para recuperação de senha por e-mail:

```powershell
fly secrets set SMTP_HOST="smtp.exemplo.com" SMTP_PORT="587" `
  SMTP_USERNAME="usuario" SMTP_PASSWORD="senha" `
  SMTP_FROM_EMAIL="contato@seudominio.com" SMTP_USE_TLS="true" `
  --app gestupsystemapi
```

## Webhook

Configure no Mercado Pago:

```text
https://gestupsystemapi.fly.dev/api/v1/webhooks/mercado-pago
```

Ative os eventos:

- `subscription_preapproval`
- `subscription_authorized_payment`

O servidor valida o header `x-signature`, consulta a API oficial e atualiza a
tabela `assinaturas`. O aplicativo consulta o resultado em
`GET /api/v1/subscription/me`.

## Fluxo

1. O usuário entra com e-mail e senha no servidor GestUpSystem.
2. O app chama `POST /api/v1/subscription/checkout`.
3. O backend cria a assinatura usando o Access Token secreto.
4. O Mercado Pago abre no navegador.
5. O Webhook confirma a atualização.
6. O app consulta o plano e libera os recursos correspondentes.

## Cancelamento

Na tela **Assinatura GestUpSystem**, clientes com assinatura aberta podem tocar
em **Cancelar assinatura**. O aplicativo pede confirmação e chama:

```text
POST /api/v1/subscription/cancel
```

O backend identifica o usuário pelo token de acesso e cancela a renovação das
cobranças abertas no Mercado Pago. O plano Pro ou Premium permanece liberado
até a data final do período mensal ou anual já pago. Somente após essa data a
conta volta para Free. Clientes, ordens de serviço, materiais, agenda,
financeiro e demais dados permanecem salvos.

O cancelamento interrompe cobranças futuras, sem retirar antecipadamente o
acesso adquirido. Uma nova assinatura pode ser contratada posteriormente pela
mesma tela.
