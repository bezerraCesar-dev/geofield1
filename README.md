<div align="center">

# GeoField

**Medir em campo, com ou sem sinal.**

<p>
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.50.1-02569B?logo=flutter&logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-3.14.0-0175C2?logo=dart&logoColor=white">
  <img alt="Supabase" src="https://img.shields.io/badge/Supabase-backend-3ECF8E?logo=supabase&logoColor=white">
  <img alt="Drift" src="https://img.shields.io/badge/Drift-offline--first-6B4FBB">
  <img alt="Mobile" src="https://img.shields.io/badge/Android%20%7C%20iOS-mobile-1F2723">
</p>

<p>
  <img alt="Analyzer" src="https://img.shields.io/badge/analyzer-limpo-2E7D32">
  <img alt="Testes" src="https://img.shields.io/badge/testes-87%20passando-2E7D32">
  <img alt="APK debug" src="https://img.shields.io/badge/APK%20debug-gerado-2E7D32">
</p>

</div>

---

O GeoField é um app Flutter para acompanhar levantamentos topográficos feitos com equipamento profissional. Ele não tenta transformar o celular em estação total: a medição continua sendo feita por estação total ou GNSS; o app entra depois, para organizar as coordenadas, conferir o CRS, visualizar os pontos no mapa, calcular área e perímetro e levar os dados para fora.

A ideia nasceu de uma necessidade bem prática: quem trabalha em campo nem sempre tem internet, mas precisa consultar o levantamento, anotar o que aconteceu, guardar fotos e exportar o resultado sem depender de um notebook.

> [!IMPORTANT]
> O app **não captura coordenadas pelo celular** e não pede permissão de localização. Os dados vêm do equipamento profissional.

## Autores

<table align="center">
  <tr>
    <td align="center" width="50%"><strong>César Bezerra Leite de Lira</strong></td>
    <td align="center" width="50%"><strong>Walber Santana dos Santos Filho</strong></td>
  </tr>
  <tr>
    <td align="center" colspan="2"><strong>Orientador:</strong> Prof. Petros Barreto Silva</td>
  </tr>
</table>

## Sumário

- [O que dá para fazer hoje](#o-que-dá-para-fazer-hoje)
- [O fluxo, do começo ao fim](#o-fluxo-do-começo-ao-fim)
- [Por dentro do projeto](#por-dentro-do-projeto)
- [Estrutura do projeto](#estrutura-do-projeto)
- [Como rodar](#como-rodar)
- [Configuração do Supabase](#configuração-do-supabase)
- [Testes e verificação](#testes-e-verificação)
- [O que ainda está em aberto](#o-que-ainda-está-em-aberto)
- [Decisões que valem saber](#decisões-que-valem-saber)
- [Documentação interna](#documentação-interna)

## O que dá para fazer hoje

**Conta e levantamentos**

- Criar conta, entrar com e-mail/senha ou Google e recuperar a senha.
- Criar, editar, listar e finalizar levantamentos.
- Manter levantamentos em andamento e finalizados separados na Home.

**Importação e conferência**

- Importar arquivos `CSV`, `TXT` e `ASC` gerados por estação total ou GNSS.
- Detectar automaticamente delimitador, cabeçalho, encoding e separador decimal.
- Confirmar o CRS antes de importar: WGS 84, SIRGAS 2000 e UTM WGS 84/SIRGAS 2000 nos fusos 18S a 25S.
- Conferir o preview, remover linhas problemáticas e acompanhar avisos de validação.
- Guardar as coordenadas originais (E/N ou latitude/longitude) junto com a conversão para WGS84.

**Mapa e cálculos**

- Visualizar os pontos em um mapa somente de leitura.
- Tocar em um marcador para ver código do ponto, latitude/longitude, CRS de origem e coordenadas originais.
- Calcular distância, perímetro e área em metros, hectares e m².

**Campo e compartilhamento**

- Registrar anotações por levantamento.
- Tirar fotos pela câmera e mantê-las no dispositivo.
- Exportar o CSV de um levantamento finalizado.
- Compartilhar o arquivo pela folha nativa do sistema.
- Sincronizar levantamentos, pontos e lotes de importação com o Supabase quando houver conexão.

## O fluxo, do começo ao fim

1. O profissional cria ou abre um levantamento.
2. Importa o arquivo de coordenadas medido no equipamento.
3. O app mostra o que detectou (delimitador, encoding, cabeçalho e decimal) e pede a confirmação do CRS.
4. O preview permite revisar os pontos antes de gravar.
5. A importação é aditiva: os pontos antigos do levantamento continuam intactos.
6. O mapa mostra os vértices na ordem importada.
7. Área, perímetro e distância são calculados conforme o CRS de origem.
8. O profissional pode registrar anotações e fotos.
9. Ao finalizar, o levantamento deixa de aparecer como “em andamento”.
10. Nos detalhes do levantamento finalizado, o CSV pode ser exportado e compartilhado.

> [!TIP]
> Se não houver levantamento ativo, a Home abre o formulário antes de importar, anotar ou fotografar. Assim o usuário nunca fica com um arquivo solto sem um levantamento para recebê-lo.

## Por dentro do projeto

| Camada | Tecnologia | Papel no app |
| :--- | :--- | :--- |
| App | Flutter 3.50.1 / Dart 3.14.0 | Interface e regras do aplicativo |
| UI | `material_ui` | Componentes visuais; o projeto não migra para `flutter/material.dart` |
| Dados locais | Drift + `syncable` | Armazenamento offline-first e base para sincronização |
| Backend | Supabase | Autenticação, Postgres, RLS e Realtime |
| Mapa | `flutter_map` + `latlong2` | Visualização dos pontos e enquadramento |
| Importação | parser próprio + `file_picker` + `proj4dart` | Leitura, validação e conversão de CRS |
| Exportação | CSV local + `share_plus` | Geração do arquivo e compartilhamento nativo |
| Fotos | `image_picker` + `path_provider` | Captura e armazenamento no dispositivo |
| Conectividade | `connectivity_plus` | Indicação do estado da conexão |
| Ambiente | `flutter_dotenv` | Leitura das credenciais do Supabase |

- **Fotos**: ficam em `geofield-photos/<surveyId>` e não são enviadas ao Supabase Storage.
- **Arquivo importado**: uma cópia fica em `geofield-imports/<batchId>/`.
- **CSV exportado**: fica em `geofield-exports/`.
- **Conflitos**: a versão com `updated_at` mais recente vence, tanto no Drift quanto no trigger `discard_older_updates()` do schema remoto.

## Estrutura do projeto

```text
lib/
├── config/       # ambiente, Supabase e flags de desenvolvimento
├── data/         # banco Drift, repositórios e SyncService
├── models/       # Survey, SurveyPoint, Note, Photo, ImportBatch etc.
├── screens/      # login, Home, levantamentos, importação, mapa, notas, fotos, perfil
├── services/     # autenticação, importação, CRS, cálculos, exportação e compartilhamento
└── widgets/      # componentes compartilhados, como o estado de conectividade

supabase/
└── schema.sql    # tabelas, RLS, índices, trigger de conflito e Realtime

test/             # parser, CRS, cálculos, telas, exportação e sync
```

> [!NOTE]
> O arquivo `lib/data/app_database.g.dart` é gerado pelo `build_runner`. Não edite esse arquivo à mão.

## Como rodar

### Pré-requisitos

- Flutter 3.50.1 ou compatível.
- Dart 3.14.0 ou compatível.
- Android Studio/Xcode ou um dispositivo físico configurado.

### Configuração

1. Crie o arquivo `.env` a partir do exemplo:

   ```bash
   cp .env.example .env
   ```

   No Windows, também vale copiar e renomear pelo Explorer.

2. Preencha as variáveis:

   | Variável | Para que serve |
   | :--- | :--- |
   | `SUPABASE_URL` | URL do projeto Supabase |
   | `SUPABASE_ANON_KEY` | Chave pública/anon ou publishable |

   ```dotenv
   SUPABASE_URL=https://seu-projeto.supabase.co
   SUPABASE_ANON_KEY=sua-chave-publica
   ```

   Use apenas a chave pública/anon ou publishable. **Nunca coloque a `service_role` no app.**

3. Instale as dependências:

   ```bash
   flutter pub get
   ```

4. Rode o app:

   ```bash
   flutter run
   ```

> [!TIP]
> Se o `flutter pub get` reclamar de suporte a symlink no Windows, ative o Developer Mode em `Configurações > Sistema > Para desenvolvedores` ou execute o terminal como administrador.

### Comandos do dia a dia

| Comando | Quando usar |
| :--- | :--- |
| `flutter pub get` | Depois de alterar o `pubspec.yaml` |
| `flutter run` | Para rodar no emulador ou dispositivo |
| `dart run build_runner build` | Depois de alterar tabelas ou modelos do Drift |
| `dart analyze` | Para conferir erros, avisos e lints |
| `flutter test` | Para rodar a suíte de testes |
| `flutter build apk --debug` | Para gerar o APK de desenvolvimento |

## Configuração do Supabase

1. Crie um projeto no Supabase.
2. Abra o SQL Editor e execute o conteúdo de `supabase/schema.sql`.
3. Preencha `SUPABASE_URL` e `SUPABASE_ANON_KEY` no `.env`.
4. Para o login com Google, ative o provedor no Supabase.
5. Em **Authentication > URL Configuration**, cadastre o redirect:

   ```text
   geofield://login-callback
   ```

   No web, cadastre também a origem usada no desenvolvimento (por exemplo, `http://localhost:8080`).

O schema já inclui RLS por usuário, índices, triggers de conflito e publicação Realtime para as tabelas usadas pelo `syncable`.

## Testes e verificação

| Verificação | Estado atual |
| :--- | :--- |
| `dart analyze` | Sem issues |
| `flutter test` | 87 testes passando |
| `flutter build apk --debug` | APK gerado em `build/app/outputs/flutter-apk/app-debug.apk` |

A suíte cobre, entre outras coisas:

- detecção de delimitador, encoding e decimal;
- conversão de CRS e pontos de referência;
- cálculos geodésicos e planares;
- fluxo guiado de importação;
- criação, edição e finalização de levantamentos;
- exportação e compartilhamento do CSV;
- mapa somente de leitura;
- sincronização e regra de conflito por `updated_at`.

## O que ainda está em aberto

- [ ] Sincronizar `notes` e `photos` com o Supabase. O schema remoto já está preparado, mas o app ainda mantém essas duas tabelas apenas no dispositivo.
- [ ] Criar a tela de configurações e edição de perfil.
- [ ] Substituir o ícone provisório `Icons.eco` pelo SVG definitivo da marca.
- [ ] Cadastrar o redirect `geofield://login-callback` no Supabase Dashboard.
- [ ] Levar o tratamento de conflitos para a interface, com mensagens mais explícitas.
- [ ] Ampliar a cobertura de testes de integração com um projeto Supabase real.

## Decisões que valem saber

| Decisão | Efeito prático |
| :--- | :--- |
| Sem captura por celular | As coordenadas vêm de estação total ou GNSS; o app não pede localização |
| Exclusão lógica | Nada é apagado fisicamente; o campo `deleted` controla a visibilidade |
| Exportação nos detalhes | O CSV existe apenas em levantamentos finalizados e sempre usa o `surveyId` aberto |
| Notas e fotos locais | O schema remoto existe, mas a sincronização dessas tabelas ainda não está ligada |
| `kDevBypassAuth = false` | O app abre no login; a flag serve apenas para desenvolvimento sem Supabase |
| Dados reais ou neutros | O app não embute credenciais nem inventa dados de exemplo |

## Documentação interna

O `AGENTS.md` guarda o contexto do projeto, as decisões travadas, o estado atual e as armadilhas conhecidas. Vale ler antes de mexer em partes sensíveis como importação, sincronização, mapa e exportação.

---

<p align="center">
  Desenvolvido por <strong>César Bezerra Leite de Lira</strong> e <strong>Walber Santana dos Santos Filho</strong><br>
  Orientação: <strong>Prof. Petros Barreto Silva</strong>
</p>
