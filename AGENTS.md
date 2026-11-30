# AGENTS.md — GeoField

Documento de contexto compartilhado para o OpenCode (e para qualquer agente que trabalhe neste repositório). Leia antes de alterar qualquer arquivo. Em caso de conflito entre este documento e o código, **o código vigente vence**; atualize este arquivo quando uma decisão mudar.

## 1. Visão do projeto

**GeoField** é um app mobile Flutter/Dart, offline-first, para levantamentos topográficos e captura de pontos GPS em campo. Público-alvo: agrimensores, topógrafos e profissionais que medem terrenos. O app permite criar levantamentos, capturar pontos (manual e automático), visualizar em mapa, calcular distância/perímetro/área e sincronizar com Supabase quando houver conexão.

**Slogan interno:** medir em campo, com ou sem sinal.

## 2. Stack fixa (não alterar sem discussão)

- Flutter 3.50.1 / Dart 3.14.0 (stable)
- **UI:** `package:material_ui/material_ui.dart` — **não migrar** para `package:flutter/material.dart`. `dart fix --dry-run --code=migrate_design_widgets` retornou `Nothing to fix!`.
- **Backend:** `supabase_flutter ^2.18.3` (inicializa com `publishableKey`; `anonKey` está depreciado). Auth por e-mail/senha + Google via `signInWithOAuth` com `redirectTo: 'geofield://login-callback'`. **Sem `google_sign_in` e sem client IDs no app.**
- **Banco local:** Drift (`drift ^2.35.4`, `drift_flutter ^0.3.1`) + `syncable ^1.0.3`. Código gerado em `lib/data/app_database.g.dart` — **não editar manualmente**.
- **Mapa:** `flutter_map ^8.3.2` + `latlong2 ^0.10.1`.
- **Localização:** `geolocator 14.0.1` (fixado) para leitura pontual: `isLocationServiceEnabled` → `checkPermission` → `requestPermission` → `getCurrentPosition`. Usado ao abrir Medir terreno (centro/marcador do mapa) e no botão “Coletar ponto”. O modo de caminhamento usa `getPositionStream` com `LocationSettings(accuracy: high, distanceFilter: 5)`. Versões `>= 14.0.3` conflitam com `connectivity_plus 7.3.2` (`dbus`), por isso o pin. `flutter_offline_background_location ^1.0.0` permanece no stack e é resolvido por `dependency_overrides` para a cópia local em `plugins/flutter_offline_background_location`, mas não é mais usado na captura da tela.
- **Permissões:** `permission_handler ^13.0.2` permanece declarado para o plugin legado; o fluxo atual de localização usa `geolocator` e pede apenas `locationWhenInUse`. Sem background location.
- **Conectividade:** `connectivity_plus ^7.3.2`.
- **Env:** `flutter_dotenv ^6.0.2`.
- **Utilitários:** `uuid ^4.6.0`, `equatable ^3.0.0`.
- **Fotos:** `image_picker ^1.2.4` + `path_provider ^2.1.6` (declarado explicitamente; antes era transitivo). Nada é enviado ao Supabase Storage.
- **Dev:** `drift_dev ^2.35.3`, `build_runner ^2.17.1`.

## 3. Estrutura de pastas
lib/
app.dart # MaterialApp + AuthGate
main.dart # bootstrap: Env.load → SupabaseConfig.initialize → runApp
config/
env.dart # leitura de SUPABASE_URL / SUPABASE_ANON_KEY
supabase_config.dart # Supabase.initialize + client
dev_flags.dart # kDevBypassAuth (temporário, ver §7)
data/
app_database.dart # Drift + syncable
app_database.g.dart # gerado, não editar
models/
survey.dart # row class Survey (status: in_progress/finished)
point.dart # row class SurveyPoint (+ toLatLng())
note.dart # row class Note
photo.dart # row class Photo
repositories/
survey_repository.dart, point_repository.dart, note_repository.dart, photo_repository.dart
screens/
foundation_home.dart # referência histórica da Etapa 2 (não usada como home)
main_shell.dart # bottom nav: Início / Levantamentos / Perfil
auth/
auth_gate.dart # decide entre LoginScreen e MainShell
login_screen.dart # login real
home/home_screen.dart # Home real
measure/measure_screen.dart # mapa + captura GPS automática (botão principal) + manual/mapa
measure/measure_calculations.dart # funções legadas (Offset) e geodésicas (LatLng)
notes/notes_screen.dart # anotações persistidas no Drift
photo/photo_screen.dart # tela única de fotos (CameraScreen removida)
survey_details/survey_details_screen.dart # detalhes + exportação CSV
surveys/ # cadastro e listagem de levantamentos
profile/profile_screen.dart # Perfil real (nome/e-mail/resumo/sair)
services/
auth_service.dart # encapsula Supabase Auth; traduz erros para pt-BR
current_position_service.dart # leitura pontual via geolocator; injetável
gps_capture_service.dart # captura legada via foreground service; injetável
photo_capture.dart # abstração da câmera (image_picker) + cópia local
export_service.dart # CSV sem dependência nova, gravado em geofield-exports
widgets/
connectivity_state.dart # detecção de conectividade
supabase/
schema.sql # tabelas, RLS, trigger de conflito, publicação Realtime
plugins/flutter_offline_background_location/ # fork local BSD-3-Clause; corrige Kotlin e migra para Built-in Kotlin
DESIGN.md # tokens visuais extraídos do Figma
.env # credenciais locais (ignorado no git)
.env.example # placeholders exatos


## 4. Banco de dados Supabase

Tabelas em `supabase/schema.sql` (executar manualmente no SQL Editor do Supabase):

- `public.surveys` — `id`, `user_id`, `created_at`, `updated_at`, `deleted`, `name`, `description`, `status` (`in_progress`/`finished`). PK `(id, user_id)`.
- `public.points` — `id`, `user_id`, `survey_id`, `created_at`, `updated_at`, `deleted`, `latitude`, `longitude`, `accuracy`, `source` (`manual`/`automatic`), `captured_at`. PK `(id, user_id)`.
- `public.notes` — `id`, `user_id`, `survey_id`, `created_at`, `updated_at`, `deleted`, `title`, `body`. PK `(id, user_id)`.
- `public.photos` — `id`, `user_id`, `survey_id`, `created_at`, `updated_at`, `deleted`, `image_path`, `captured_at`. PK `(id, user_id)`.

Já inclui: RLS por `auth.uid() = user_id`, trigger `discard_older_updates()` (descarta atualização mais antiga em conflito entre dispositivos), publicação `supabase_realtime` para `syncable`. O schema remoto de notes/photos foi preparado, mas o `SyncService` continua sincronizando apenas surveys/points; anotações e fotos são locais por enquanto.

## 5. Decisões travadas

- Exclusão é **lógica** (`deleted`), nunca física.
- `material_ui` mantido; não migrar.
- `geolocator` foi adicionado por decisão explícita e fixado em 14.0.1; a decisão antiga de “não adicionar” está revogada.
- Google OAuth sem `google_sign_in`; redirect `geofield://login-callback` (filtro de intent já no `AndroidManifest.xml`; falta cadastrar a URL no Supabase Dashboard).
- `AuthService` usa `SupabaseConfig.client` (que retorna `Supabase.instance.client`) para respeitar a inicialização feita em `main.dart`.
- `AuthException` é traduzido para `AuthFailure` com mensagem em pt-BR; erros do stream não chegam à UI.
- `signUp` e `resetPasswordForEmail` usam `kAuthRedirectTo` (`geofield://login-callback`).
- Todos os valores visuais vêm de `DESIGN.md`. Se um valor do print não estiver no `DESIGN.md`, usar o valor do print e registrar em comentário no código que veio do print.
- `hover`/`disabled`/`focus` não foram definidos no Figma: implementar apenas estado normal; `disabled` usa opacidade padrão do Material 3, com comentário registrando a decisão. **Não inventar cores de hover/focus.**
- Não inventar credenciais, IDs ou dados fictícios. Onde o print mostra dados de exemplo (nome, levantamento, coordenadas), usar dados reais quando existirem e placeholders neutros quando não existirem.
- Status do levantamento: apenas `'in_progress'` e `'finished'`.
- Medir terreno nunca cria levantamento sozinho: sem `initialSurveyId`, exibe aviso e bloqueia ações. Home, Detalhes e Medir passam o `surveyId` para anotações/fotos.
- Pontos manuais/de mapa têm `accuracy = null`; pontos por GPS guardam a precisão informada pelo dispositivo e o instante do registro (`capturedAt`).
- O botão principal “Coletar ponto” captura GPS automaticamente. Entrada manual e toque no mapa continuam como alternativa explícita (“Inserir coordenadas manualmente”).
- `GeolocatorCurrentPositionService` pede permissão quando necessário, lê uma posição nova com `LocationAccuracy.high` e devolve `Position` (`accuracy`/`timestamp` do dispositivo). A tela usa o mesmo serviço na abertura e no botão principal; sem background location.
- `MeasureScreen` usa um `MapController` externo `final`, movido somente após `onMapReady` (ou já no `initialCenter` se a posição chegar antes do primeiro build). `dispose()` desativa o flag `_mapReady` e chama `_mapController.dispose()` — o `FlutterMap` não descarta controllers externos nesta versão. Nenhum callback assíncrono usa o controller sem `mounted`.
- Se `position.accuracy > 20` m, o ponto ainda é salvo e a mensagem avisa para conferir a precisão; não há bloqueio nem nova tentativa obrigatória.
- `GpsCaptureService` (legado, mantido para compatibilidade) pede `locationWhenInUse` e `notification`, inicia o foreground service do plugin, espera o primeiro registro fresco (45 s) e encerra o serviço. Não é mais o caminho padrão da tela.
- Photos: `image_picker` + `path_provider`; arquivo copiado para `geofield-photos/<surveyId>` e só o caminho vai ao Drift. Sem vínculo com localização.
- CSV gerado sem dependência nova, com BOM UTF-8, escape RFC 4180 e a coluna obrigatória `aviso_precisao_gps`. `path_provider` é declarado explicitamente porque o código importa direto.
- `android/app/build.gradle.kts` usa `compileSdk = 37` explicitamente: `permission_handler_android 14.1.1` exige 37, enquanto `flutter.compileSdkVersion` ainda retorna 36. O SDK 37 já está instalado.
- O plugin de localização é um fork local (BSD-3-Clause) ligado por `dependency_overrides`: `arrayOf<Any?>()` explícito no Kotlin, KGP removido em favor do Built-in Kotlin do Flutter e `compileSdk 37`. Nunca editar o cache do Pub como solução permanente.

## 6. Estado atual do código

**Concluído e validado** (`dart analyze` limpo, `flutter test` com 69 testes passando, `build_runner`, `pub get` e `flutter build apk --debug` executados com sucesso):

- Etapas 1–4.3: fundação, AuthService, MainShell, login/cadastro/recuperação e Home real.
- Tronco A: CRUD de levantamentos com `status` (`in_progress`/`finished`), `SurveyFormScreen` retorna `Survey?`, Detalhes reais.
- Tronco B: Home usa levantamento em andamento; sem ativo, abre formulário antes de Medir/Anotações/Fotos; finalização confirma e grava status.
- Tronco C: `MeasureScreen` com `FlutterMap`, leitura de posição via `geolocator` ao abrir (centro + marcador azul) e no botão principal “Coletar ponto” (nova leitura, `source = 'automatic'`, `accuracy` real), entrada manual e toque no mapa como alternativas, marcadores/polyline/polygon; cálculos geodésicos reais em `measure_calculations.dart` (m², ha e m). Funções legadas com `Offset` mantidas para compatibilidade. Overflow dos botões/cabeçalho em telas estreitas corrigido com texto flexível, `ellipsis` e altura 56. Saída da tela protegida com `mounted`/`maybeOf`; `MapController` externo `final` movido somente após `onMapReady` e descartado no `dispose()`.
- Tronco D: schema local v3 com `notes` e `photos` + migração não destrutiva; modelos `Note`/`Photo`; repositórios locais; `NotesScreen` com persistência e exclusão lógica; `PhotoScreen` única com `image_picker`, arquivo salvo no dispositivo e miniatura real; `CameraScreen` removida; schema remoto preparado; permissões de câmera Android/iOS.
- Tronco E: `ExportService` CSV (BOM, RFC 4180, aviso de precisão), botão “Exportar CSV” nos detalhes e “Compilar planilha” na Home; `ProfileScreen` real com nome/e-mail, resumo local e “Sair” via `AuthService.signOut()`.
- Tronco F: `GeoCalculationService` centraliza área/perímetro/distância geodésicos (equivalente ao `SphericalUtil`) com `latlong2`; `measure_calculations.dart` virou wrapper compatível. Modo de caminhamento em `MeasureScreen` escuta `getPositionStream`, grava pontos automáticos a cada 5 m, descarta posições com `accuracy > 20` m (aviso único) e exige 3 pontos para resumir área/perímetro. `SurveyMapViewScreen` mostra pontos de levantamentos finalizados (somente leitura) e é aberta nos Detalhes e em Medir.
- `maps_toolkit2` foi **vetado**: todas as versões publicadas exigem `latlong2 ^0.8.1` e SDK `< 3.0.0`, incompatíveis com `latlong2 ^0.10.1` / Dart 3.14. A lógica equivalente está no serviço interno.
- `kDevBypassAuth = false`; `test/widget_test.dart` verifica a tela de login.

**Pendente:**

- Ligar `notes`/`photos` ao `SyncService` (pull/push remoto) — schema já preparado.
- Tela de configurações e edição de perfil.
- Cadastro da URL `geofield://login-callback` no Supabase Dashboard (o filtro de intent já está no AndroidManifest).
- Substituir o logo `Icons.eco` pelo SVG do Figma.
- Captura automática contínua em segundo plano (o caminhamento em primeiro plano já funciona; a captura pontual por botão também).
- Tratamento de conflitos na UI (o trigger remoto `discard_older_updates()` já existe).
- Executar `supabase/schema.sql` no SQL Editor para criar `notes`/`photos` remotamente.

## 7. Pendências conhecidas e armadilhas

- `.env` local está vazio (`SUPABASE_URL=`, `SUPABASE_ANON_KEY=`). O usuário deve preencher. Nunca colocar a `service_role` key no app; usar apenas a publishable/anon.
- `kDevBypassAuth = false` em `lib/config/dev_flags.dart`: o app abre a tela de login. Se for ligado (`true`) para navegar sem Supabase, lembrar de desligar antes de build de produção e ajustar `test/widget_test.dart`.
- `flutter pub get` no Windows pode falhar com `Building with plugins requires symlink support`. Solução: ativar Developer Mode (`start ms-settings:developers`) ou rodar terminal como administrador. Isso não impede `dart analyze` nem `flutter test`.
- `dart run build_runner build --delete-conflicting-outputs` funciona, mas a opção `--delete-conflicting-outputs` é avisada como removida/ignorada; `dart run build_runner build` também é válido.
- A API do Figma atingiu o limite do plano Starter. **Não chamar `get_design_context` nem `get_screenshot`** até segunda ordem; usar `DESIGN.md` e as descrições em texto dos prints.
- Projeto sem commits (`git status --short` mostra `?? ./`). Fazer commit inicial antes de mudanças grandes é recomendado.
- O aviso de precisão do GPS é obrigatório onde couber: "coordenadas de GPS de smartphone não são topograficamente precisas; a precisão depende do dispositivo, do ambiente e do sinal GNSS."
- O plugin legado `flutter_offline_background_location` é Android-only, mas não participa mais da captura da tela. `geolocator` funciona no Android e no iOS; o `Info.plist` já tem `NSLocationWhenInUseUsageDescription`.
- A versão publicada 1.0.0 do plugin quebra o build com Flutter 3.50 (erro em `LocationTrackingService.kt:144` e KGP 1.9.0). Não remover o `dependency_overrides` para a cópia em `plugins/`; se atualizar o plugin, migrar também o fork.
- `flutter install -d 2310FPCA4I` sem `--debug` procura o APK release e falha; use `--debug` ou `--use-application-binary=build\app\outputs\flutter-apk\app-debug.apk`. A instalação no dispositivo pode exigir aceitar “Permitir instalação via USB” na tela do celular (`INSTALL_FAILED_USER_RESTRICTED`).
- A captura por botão usa `getCurrentPosition` com `timeLimit` de 20 s; sempre pede uma posição nova e guarda `accuracy`/`timestamp` reais. O app não pede `ACCESS_BACKGROUND_LOCATION`. O caminho legado de 45 s existe apenas em `GpsCaptureService`, não é mais usado pela tela.

## 8. Regras de trabalho com o OpenCode

- Trabalhar em sub-passos pequenos, um por vez, aguardando confirmação entre eles.
- Para cada sub-passo, informar: arquivos criados/alterados, finalidade de cada um, código completo quando substituir arquivo, local exato, comandos de terminal e como testar manualmente.
- Não declarar um sub-passo concluído sem `dart analyze` limpo e `flutter test` passando.
- Não criar projeto Flutter novo. Não substituir código que funciona. Preservar `lib/config/`, `lib/data/`, `lib/models/`, `lib/widgets/connectivity_state.dart`, `lib/services/auth_service.dart`, `lib/app.dart`, `lib/main.dart`, `supabase/schema.sql`, `DESIGN.md`.
- Não inventar funcionalidades não implementadas, nem apresentar planejamento como concluído.
- Não inventar resultados de testes, credenciais, IDs ou referências.
- Textos em pt-BR. Material 3 limpo/profissional. Botões grandes.

## 9. Comandos úteis

```bash
cd C:\projetos\geofield-final\GEOFIELD
flutter pub get
dart run build_runner build
dart analyze
flutter test
flutter run
```

## 10. Histórico de decisões (ordem cronológica)
Stack fixada (Flutter, Supabase, Drift, syncable, flutter_map, flutter_offline_background_location).

material_ui mantido; sem migração.

Inicialmente sem geolocator (respeitar intervalMinutes do plugin); decisão revogada a pedido explícito: `geolocator 14.0.1` passa a ser a leitura pontual padrão.

Google OAuth via signInWithOAuth + geofield://login-callback; sem google_sign_in.

.env local criado vazio para o asset existir.

DESIGN.md gerado a partir do Figma (tokens reais).

Bypass de autenticação via kDevBypassAuth para navegar enquanto o Supabase não está configurado.

8.Home real implementada com dados reais quando existirem e placeholders neutros quando não existirem.

Tronco A: status `'in_progress'`/`'finished'`; SurveyForm retorna `Survey?`; exclusão lógica retorna `null`.

Tronco B: Home abre formulário antes de Medir/Anotações/Fotos quando não há levantamento ativo.

Tronco C: medição geodésica com `latlong2`; funções legadas com `Offset` preservadas; pontos manuais/de mapa com `accuracy = null`.

Tronco D: `image_picker` + `path_provider`; fotos apenas no dispositivo; `CameraScreen` removida; schema local v3; permissões Android/iOS; sync remoto de notes/photos preparado mas desligado.

Tronco E: CSV sem dependência nova (BOM + RFC 4180 + aviso de precisão); Perfil real com logout via `AuthService.signOut()`.

Captura de pontos: dependências de localização/permissão ativadas; permissão ao tocar em "Coletar ponto"; `GpsCaptureService` com `getLocations(sinceTimestamp:)`; ponto automático com `accuracy`, `capturedAt` e `source = 'automatic'`; entrada manual mantida em botão separado; overflow dos botões corrigido; 52 testes verdes.

Build Android: `compileSdk = 37`; fork local do plugin de localização com `arrayOf<Any?>()` e Built-in Kotlin (sem KGP); `flutter build apk --debug` sem avisos e 52 testes verdes.

Geolocator: `CurrentPositionService` injetável devolvendo `CurrentPositionResult` com `Position?`; `GeolocatorCurrentPositionService` fixado em 14.0.1 por conflito de `dbus` com `connectivity_plus`; leitura ao abrir centraliza o mapa e desenha marcador azul; botão principal relê a posição e grava `accuracy` real; negação de permissão mantém a tela funcional; `Info.plist` iOS ganhou `NSLocationWhenInUseUsageDescription`.

MapController/ciclo de vida: controller externo `final` no `State`, movido só depois de `onMapReady` (ou já via `initialCenter` se a posição chegar antes do primeiro build) e nunca após `dispose`. No `flutter_map 8.3.2` o `MapController` **tem** `dispose()` e o `FlutterMap` não descarta controllers externos, então o `State.dispose()` chama `_mapController.dispose()`. `mounted`/`ScaffoldMessenger.maybeOf` e testes de saída com Future pendente eliminam o assertion `_dependents.isEmpty`; cabeçalho e chip de pontos usam `ellipsis` para telas de 320 px. 60 testes verdes e `flutter build apk --debug` concluído.

Caminhamento e mapa de finalizados: `maps_toolkit2` vetado por incompatibilidade com `latlong2 ^0.10.1`/Dart 3.14; `GeoCalculationService` usa `latlong2` (Vincenty para distância, Chamberlain–Duquette para área). `CurrentPositionService.getPositionStream()` usa `accuracy: high` e `distanceFilter: 5`. `MeasureScreen` grava pontos automáticos com `accuracy`/`capturedAt`, descarta `accuracy > 20` m e só mostra resumo com 3+ pontos. `SurveyMapViewScreen` abre nos Detalhes e em Medir para surveys `finished`. 69 testes verdes e APK debug gerado.