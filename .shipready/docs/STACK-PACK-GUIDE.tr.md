[English](STACK-PACK-GUIDE.md) | Türkçe

# Yığın paketi rehberi

Bu rehber, herhangi bir teknoloji (Node/NestJS, Python/FastAPI, Java/Spring, Go, ...) için
shipready yığın paketinin (stack pack) nasıl yazılacağını anlatır. Hem insanlar için yazıldı hem
de yeni bir paket üreten bir yapay zeka kodlama asistanının izleyeceği talimat olarak. "Zorunlu"
denen her şeyi sondaki kabul ölçütü (acceptance bar) denetler.

Gereksinimlerin tek doğru kaynağı `requirements.md` dosyasıdır (bir projede
`.shipready/requirements.md`, shipready deposunda `core/requirements.md`). Aşağıdaki tabloda
gereksinim metni o dosyadan İngilizce olarak aynen alınmıştır. İkisi çelişirse `requirements.md`
geçerlidir.

Çalışılmış örnek `dotnet-react` paketidir (ASP.NET Core 10, EF Core, PostgreSQL, React). Örnek
sütunundaki yollar, bu paketten üretilmiş bir projenin köküne göredir.

## İçindekiler

1. Paket nedir
2. Paketin sağlaması gereken komutlar
3. Her aracın komutları nasıl çağırdığı
4. Gereksinim başına güvenli varsayılan ve test (SR-01 ile SR-26)
5. SR satırı olmayan ek kontroller
6. CI ve Dependabot bağlantısı
7. Kabul ölçütü ve sabotaj denetimi
8. Yapılmayacaklar
9. Paket üreten bir yapay zeka asistanı için kontrol listesi

## 1. Paket nedir

shipready deposunda bir paket `stacks/<ad>/` altında durur:

| Yol | Zorunlu | Ne |
| --- | --- | --- |
| `template/` | evet | Yeni projenin kök klasörü: kod, testler, `shipready.json`, `CLAUDE.md`, `SPEC.md`, `README.md`, `.gitignore`, `docs/adr/` |
| `template/shipready.json` | evet | Komutlar ve her gereksinime eşlenen test |
| `template/scripts/setup-secrets.ps1` ve `.sh` | yığın yerel sır (secret) istiyorsa | Sırları çalışma ağacının (working tree) dışında üretir; first-run çalıştırır |
| `ci/ci.yml` | evet | `core/ci/ci.template.yml` artı araç zinciri (toolchain) adımları |
| `ci/dependabot.yml` | evet | `core/ci/dependabot.yml` artı yığının paket ekosistemleri |
| `README.md` | evet | Gereksinim haritası (ID, onu uygulayan dosya, onu kanıtlayan test), sürümler, kararlar |

`scripts/new-project.*` ve `scripts/export-template.* --stack <ad>` yalnızca git tarafından
izlenen dosyaları kopyalar. Paketi denemeden önce commit edin.

## 2. Paketin sağlaması gereken komutlar

`template/shipready.json` içinde `commands` altına yazılır:

| Anahtar | Zorunlu | Sözleşme |
| --- | --- | --- |
| `install` | önerilir | Araçları ve bağımlılıkları kilit dosyalarından (lock files) kurar. first-run çalıştırır. |
| `build` | evet | İstemci paketi (bundle) dahil her şeyi derler. Çıkış kodu 0 = başarı. |
| `lint` | evet | Lint hatalarında **ve** biçim (format) farklarında dosya değiştirmeden başarısız olur. Uyarılar hata sayılır. |
| `format` | isteğe bağlı | `lint` zaten yapmıyorsa biçimi dosya değiştirmeden denetler. |
| `test` | evet | Bütün otomatik test takımını çalıştırır: birim, entegrasyon (gerçek veritabanı, örneğin bir konteynerde) ve istemci testleri. |

Göç kayması denetimi (migration drift check): veritabanı olan bir paket, veri modelinde göçü
(migration) yazılmamış bir değişiklik olduğunda başarısız olan bir komut da sağlamalıdır
(dotnet-react:
`dotnet ef migrations has-pending-model-changes --project src/App.Infrastructure --startup-project src/App.Api`).
Bunun için `shipready.json` anahtarı yoktur: paketin CI `build-test` işinde bir adım olarak
çalıştırın ve şablonun `CLAUDE.md` dosyasında listeleyin.

Her komut için kurallar:

- Proje kökünden, **bash** ve **PowerShell 7** içinde aynı sonuçla çalışır. `&&` ile bağlanmış
  düz araç çağrıları kullanın (iki kabuk da destekler). Yalnızca bash'e özgü sözdizimi
  (`$(...)`, `VAR=x komut`, hataları gizleyen `;` zincirleri, glob) ya da yalnızca PowerShell'e
  özgü sözdizimi kullanmayın.
- Başarısızlıkta sıfırdan farklı kodla çıkar; hiçbir zaman soru sormaz, terminal istemez.
- Ortamda sır istemez; entegrasyon testleri ihtiyaç duyduklarını (konteyner, rastgele parola)
  çalışırken üretir.
- `<...>` gibi görünen bir değer yer tutucudur (placeholder): kancalar onu atlar, preflight onu
  tanımlanmamış olarak raporlar, hiçbir zaman geçti (pass) saymaz.

dotnet-react:

```json
"install": "dotnet tool restore && dotnet restore App.slnx && npm ci --prefix web --no-audit --no-fund",
"build": "dotnet build App.slnx && npm --prefix web run build",
"lint": "dotnet format App.slnx --verify-no-changes && npm --prefix web run lint",
"test": "dotnet test --solution App.slnx && npm --prefix web test"
```

## 3. Her aracın komutları nasıl çağırdığı

| Çağıran | Ne zaman | Komutlar | Nasıl çalıştırır |
| --- | --- | --- | --- |
| `preflight.ps1` | istenince, teslimden önce | `build`, `lint`, `test` | Proje kökünde `pwsh -NoProfile -NonInteractive -Command <komut>` |
| `preflight.sh` | aynı | `build`, `lint`, `test` | Proje kökünde `bash -c "<komut>"` |
| lefthook `pre-commit` | her commit | sahnelenmiş (staged) değişikliklerde gitleaks, sonra `format`, `lint` | `bash .shipready/scripts/run-project-command.sh <ad>` (`bash -c`) |
| lefthook `pre-push` | her push | `test` | aynı betik |
| Claude Code Stop kancası | asistan bitirmek istediğinde | `build`, sonra `test` | `bash -c`; sonuç çalışma ağacının parmak izine göre önbelleğe alınır; hata bitirmeyi engeller (çıkış kodu 2) |
| CI `build-test` işi | her push ve çekme isteği (pull request) | `build`, `lint`, `test` | `SHIPREADY_REQUIRE_COMMAND=1` ile `run-project-command.sh`; eksik ya da yer tutucu komut başarısız olur |
| `first-run.ps1` / `.sh` | bir makinedeki ilk çalıştırma | `install` | pwsh `-Command` / `bash -c` |

Preflight sonuçları gereksinimlere eşler: `cmd-build`, `cmd-lint`, `cmd-test` (SR-22) komut 0 ile
çıkınca geçer. Bir `test` belirteci (token), `controls.<ID>.test` metni `controls.<ID>.file`
dosyasında bulunduğunda **ve** `test` komutu geçtiğinde geçer. Bu yüzden test adı o dosyada
harfi harfine geçmelidir (üretilmiş bir görünen ad değil, yöntem ya da test adı).

## 4. Gereksinim başına güvenli varsayılan ve test

Kanıt (Proof) belirteçleri: `test` = `shipready.json` içinde eşlenmiş adı belli test;
`gitleaks`, `semgrep`, `trivy`, `hadolint` = core'un çalıştırdığı tarayıcılar; `cmd-*` = proje
komutları; `manual` = bir kişi kanıt kaydeder. "Yazılacak test", adı belli testin ne yapması
gerektiğidir; test, kontrol kaldırıldığında başarısız olmalıdır.

| ID | Gereksinim (requirements.md, İngilizce) | Kanıt | Uygulanacak güvenli varsayılan | Yazılacak test | dotnet-react örneği |
| --- | --- | --- | --- | --- | --- |
| SR-01 | The repository and its full git history contain no secret: no password, API key, token, private key or credential-bearing connection string. | gitleaks | Sır kurulum betiği yerel sırları çalışma ağacının **dışına** yazar; `.gitignore` `.env`, `secrets/`, anahtar ve sertifika dosyalarını kapsar; örnek yapılandırmada yalnızca yer tutucu vardır. | Kendi testiniz gerekmez: gitleaks pre-commit, preflight ve CI içinde çalışır. | `scripts/setup-secrets.*` dosyası `~/.shipready-secrets/<UserSecretsId>/` altına yazar; `.gitignore` |
| SR-02 | Backend secrets are read at runtime from a secret store or platform-injected environment, and committed config files (app settings, compose files) hold only placeholders. | test | Zorunlu sır ayarları başlangıçta doğrulanır (net bir mesajla hemen durur); ortam değişkeninden, sır dosyalarından (`/run/secrets`) ya da platformun sır deposundan okunur; bağlantı dizeleri çalışma anında kurulur. | Uygulamayı yalnızca commit edilmiş yapılandırmayla başlatın: başlamayı reddeder ve eksik ayarın adını verir. İsteğe bağlı olarak commit edilmiş yapılandırmada kimlik bilgisi tarayın. | `src/App.Infrastructure/Persistence/DatabaseOptions.cs`, `src/App.Api/Composition/ContainerSecrets.cs`; `tests/App.Tests/Configuration/SecretConfigurationTests.cs` :: `App_refuses_to_start_without_the_database_password_secret` |
| SR-03 | The client bundle that reaches browsers or devices contains no credential, and the client calls the API as the signed-in end user. | test | Aynı kökenli (same-origin) oturum çerezi ya da kullanıcıya bağlı bir token akışı; istemcide API anahtarı yok; istemci derleme değişkenlerinde sır yok. | İstemciyi derleyin, çıktıdaki her dosyayı anahtar ve token desenleri için tarayın; hiçbiri bulunmamalı. | `web/src/api.ts`; `web/src/security/bundle.test.ts` :: `SR03_built_bundle_contains_no_credentials` |
| SR-04 | Every non-public endpoint requires an authenticated individual identity (end user or dedicated service account); no shared static API key grants access. | test | Bireysel kimliklerle kimlik doğrulama (authentication); kimliği doğrulanmış kullanıcı isteyen bir yedek politika (fallback policy), böylece yeni bir uç nokta (endpoint) açıkça dışarıda bırakılmadıkça korunur. | Açıkça herkese açık olmayan her rotayı listeleyin; her biri kimlik bilgisi olmadan ve sabit bir anahtar başlığıyla 401 döner. | `src/App.Api/Composition/ApiServices.cs` içindeki yedek politika; `tests/App.Tests/Security/AuthenticationTests.cs` :: `Every_protected_endpoint_returns_401_without_credentials_or_with_a_static_key` |
| SR-05 | Bearer or session tokens are accepted only after signature, validity time and audience are verified on the server. | test | İmzalı ya da şifreli oturum (HttpOnly, Secure, SameSite çerez) ya da imzası, süresi ve hedef kitlesi (audience) doğrulanan tokenlar; kısa ömür. | Kurcalanmış bir token, başka bir amaç ya da kitle için üretilmiş bir token ve süresi dolmuş bir token ayrı ayrı 401 ile reddedilir. | `ApiServices.cs` içinde `__Host-` çerez ve data protection; `AuthenticationTests.cs` :: `Tampered_foreign_purpose_and_expired_session_cookies_are_rejected` |
| SR-06 | Function-level authorization is enforced on the server and denies by default. | test | Her yetkili işlem için sunucuda denetlenen adlı politikalar ya da roller; varsayılan olarak reddet. | İzni olmayan, oturum açmış bir kullanıcı korunan her işlemde 403 alır. | `/api/admin/audit` üzerindeki `admin` politikası (`src/App.Api/Endpoints/AdminEndpoints.cs`); `tests/App.Tests/Security/AuthorizationTests.cs` :: `User_without_admin_role_gets_403_on_admin_endpoint` |
| SR-07 | Object-level authorization stops a caller from reading or changing a resource they do not own (no IDOR or BOLA). | test | Her kaynağı ID ile, aynı sorguda sahip (ya da kiracı) ID'si **ile birlikte** yükleyin; başkasının kaynağına 404 (ya da 403) dönün. | A kullanıcısı B'nin kaynağını ID ile okur, değiştirir ve kullanır: 403 ya da 404 alır ve B'nin verisi değişmez. | `src/App.Infrastructure/Persistence/AccountRepository.cs` içinde `FindOwnedAsync`, `LockOwnedAsync`, ADR 0001; `AuthorizationTests.cs` :: `User_cannot_read_or_change_another_users_account` |
| SR-08 | All input is validated against an allow-list or schema, including business limits such as positive amounts and maximum values. | test | Sınırda şema ya da açık doğrulama; iş sınırları alan (domain) katmanında; bozuk JSON ve yanlış türler 400 döner, hiçbir zaman 500 değil. | Aralık dışı, yanlış türde ve sınırı aşan girdi 400 ile reddedilir. | `src/App.Domain/Accounts/MoneyRules.cs`, `AccountService`; `tests/App.Tests/Accounts/ValidationTests.cs` :: `Invalid_input_is_rejected_with_400` |
| SR-09 | Database queries and OS calls are parameterized; no input is concatenated into an interpreter. | semgrep | Yalnızca ORM ya da parametreli sorgular; girdiyle kabuk çağrısı yok. | Kendi testiniz gerekmez: Semgrep preflight ve CI içinde çalışır. | EF Core LINQ ve parametreli `FromSql` |
| SR-10 | A money-like or multi-step business operation either completes fully or leaves no change (single transaction). | test | Her iş işlemi için, denetim (audit) satırı da içinde olmak üzere tek bir veritabanı işlemi (transaction); yalnızca her adım başarılıysa commit. | İşlemin ortasında bir hata enjekte edin (örneğin denetim kaydının eklenmesini başarısız yapın); sonrasında her bakiye ya da satır aynıdır. | `src/App.Infrastructure/Persistence/UnitOfWork.cs` (`ExecuteInTransactionAsync`); `tests/App.Tests/Accounts/TransferTests.cs` :: `Failure_injected_mid_transfer_leaves_every_balance_unchanged` |
| SR-11 | Concurrent requests cannot double-spend or overbook a limited resource, and a retried write with the same idempotency key is applied once. | test | Sabit sırayla alınan satır kilitleri (`SELECT ... FOR UPDATE`) ya da yeniden denemeli iyimser eşzamanlılık (optimistic concurrency); (sahip, anahtar) üzerinde tekil kısıtlı bir `Idempotency-Key` başlığı, kilit altında denetlenir. | Çok sayıda paralel borçlandırma bakiyeyi hiçbir zaman aşmaz; aynı anahtarla iki kez gönderilen istek bir kez uygulanır. | `LockOwnedAsync`, (sahip, anahtar) üzerinde tekil indeks; `TransferTests.cs` :: `Parallel_transfers_never_overdraw_the_balance`, `Replayed_transfer_with_same_idempotency_key_is_applied_once` |
| SR-12 | Rate limiting or other anti-automation controls protect authentication and costly or state-changing endpoints. | test | Kullanıcı başına (anonimse IP başına) genel bir sınırlayıcı ve giriş ile kayıt için daha sıkı bir sınırlayıcı; `Retry-After` ile 429; sınırlar yapılandırmada. | Yapılandırılmış sınırı aşın: `Retry-After` ile 429; giriş için de. | `src/App.Api/Security/RateLimitPolicies.cs`; `tests/App.Tests/Security/RateLimitTests.cs` :: `Exceeding_the_per_user_limit_returns_429_with_retry_after` |
| SR-13 | The service is reachable only over TLS outside local development, and responses send HSTS with max-age of at least one year and includeSubDomains. | test | Geliştirme dışında HTTPS yönlendirmesi (ya da HTTP'nin reddi) ve HSTS (max-age >= 31536000, includeSubDomains); TLS sonlandıran bir vekil (proxy) için forwarded-headers desteği. | Düz HTTP yönlendirilir ya da reddedilir; bir HTTPS yanıtı gerekli değerlerle HSTS taşır. | `src/App.Api/Composition/ApiPipeline.cs` içinde `UseHsts`, `UseHttpsRedirection`; `tests/App.Tests/Security/TransportAndHeaderTests.cs` :: `Http_is_redirected_and_https_responses_send_hsts` |
| SR-14 | Responses carry security headers: Content-Security-Policy with frame-ancestors, X-Content-Type-Options nosniff, and a Referrer-Policy. | test | Her yanıtta başlık ara katmanı (middleware): `frame-ancestors 'none'` içeren CSP, `nosniff`, sıkı bir Referrer-Policy. | Bir yanıt örneği (API, statik dosya, hata) her başlığı beklenen değerle taşır. | `src/App.Api/Composition/SecurityHeaderPolicies.cs`; `TransportAndHeaderTests.cs` :: `Responses_carry_security_headers` |
| SR-15 | API documentation, debug pages and debug modes are disabled outside development unless explicitly intended and protected. | test | API belgelerini, hata ayıklama (debug) sayfalarını ve geliştirici hata sayfalarını yalnızca geliştirme ortamında bağlayın. | Üretim (production) profilinde belge ve hata ayıklama rotaları 404 döner. | `MapOpenApi` ve Scalar yalnızca `IsDevelopment()` iken; `TransportAndHeaderTests.cs` :: `Api_docs_return_404_in_production` |
| SR-16 | Unexpected errors return a generic message without stack traces, queries, keys or tokens. | test | İlişki kimliği (correlation ID) ile genel bir problem gövdesi (RFC 9457) dönen genel bir hata işleyici; ayrıntılar yalnızca loglara gider. | Bir sunucu hatası tetikleyin: gövde geneldir ve yalnızca ilişki kimliği taşır. | `AddProblemDetails`, `UseExceptionHandler`; `tests/App.Tests/Security/ErrorAndLoggingTests.cs` :: `Unexpected_error_returns_generic_problem_with_trace_id_only` |
| SR-17 | Every state-changing business operation writes an audit record of who (authenticated identity), what, which target, when (UTC) and the correlation ID. | test | Denetim satırı değişiklikle **aynı işlem** içinde yazılır; denetlenen bir varlığı denetim satırı olmadan kaydetmeyi reddeden bir koruma; çalışma rolü denetim satırlarını güncelleyemez ve silemez. | Bir işlem yapın; her alanı dolu ve işlemi yapan kullanıcının ID'sini taşıyan bir denetim satırı oluşur. | `src/App.Infrastructure/Persistence/AuditTrail.cs`, `AuditGuardInterceptor.cs`; `tests/App.Tests/Auditing/AuditTests.cs` :: `Operation_writes_audit_record_with_acting_user` |
| SR-18 | Logs never contain credentials, tokens or sensitive data in clear, and log output is encoded against log injection. | test | Başlıklar, sorgu dizeleri ve gövdeler olmadan istek loglama; değerler temizlenir (CR/LF etkisizleştirilir); yapılandırılmış (JSON) loglar. | Token ve CR/LF girdisi taşıyan bir istek, maskelenmiş ve tek satırlık log kayıtları üretir. | `src/App.Api/Logging/RequestLoggingMiddleware.cs`, `LogSanitizer.cs`; `ErrorAndLoggingTests.cs` :: `Logs_hold_no_credentials_and_neutralize_line_breaks` |
| SR-19 | Only approved cryptography is used: no MD5 or SHA-1 for security purposes, and stored passwords use a password hashing function. | semgrep | Çatının parola özetleyicisi (password hasher: PBKDF2, bcrypt, scrypt ya da Argon2); ev yapımı kriptografi yok. | Kendi testiniz gerekmez: Semgrep preflight ve CI içinde çalışır. | ASP.NET Core Identity (PBKDF2) |
| SR-20 | No third-party dependency has a known HIGH or CRITICAL vulnerability with an available fix, and lock files are committed. | trivy | Kilit dosyaları commit edilir ve kilitli kipte kullanılır (`npm ci`, `--locked-mode`, `uv sync --locked`, `go.sum`); araç destekliyorsa kurulumda denetim. | Kendi testiniz gerekmez: preflight'ta Trivy fs, CI'da Trivy image çalışır. | `packages.lock.json`, `package-lock.json`, NuGetAudit |
| SR-21 | Container images run as a non-root user, use a pinned base image (no `latest`), and pass Dockerfile lint. | hadolint+trivy | Çok aşamalı (multi-stage) Dockerfile; temel imajlar etiket **ve** özet (digest) ile sabitlenir; küçük çalışma imajı; root olmayan `USER`; derleme argümanlarında ve katmanlarda sır yok. | Kendi testiniz gerekmez: hadolint ve Trivy yanlış yapılandırma taraması. | `Dockerfile` (chiseled imaj, `USER 1654`) |
| SR-22 | The project builds, its linters pass and its whole automated test suite passes. | cmd-build+cmd-lint+cmd-test | 2. bölümdeki komutlar. | Bütün test takımı. | `shipready.json` komutları |
| SR-23 | The service exposes a liveness endpoint and a readiness endpoint, and readiness fails while a required dependency is unavailable. | test | Bağımlılık denetimi olmayan canlılık (liveness); gerekli her bağımlılığı (veritabanı) denetleyen hazırlık (readiness). İkisi de anonim ve ucuz. | Veritabanına ulaşılamazken hazırlık 503, geri gelince 200 döner. | `/health/live`, `/health/ready`; `tests/App.Tests/HealthTests.cs` :: `Readiness_reflects_database_availability` |
| SR-24 | On a termination signal the service stops accepting new work and finishes in-flight requests within a documented timeout. | manual | Yapılandırmada, düzenleyicinin (orchestrator) bekleme süresinden kısa, belgelenmiş bir kapanma süresi. | Otomatik test gerekmez; kapanma sırasında süren isteklerin tamamlandığı bir çalıştırmayı `manual.SR-24` altına kaydedin. | `Shutdown:TimeoutSeconds` 30 sn, compose `stop_grace_period` 40 sn |
| SR-25 | Data can be restored from backup, and a restore has been performed and recorded with a date. | manual | Yedekleme ve geri yükleme yöntemini belgeleyin. | Yok; tarihli geri yükleme tatbikatını `manual.SR-25` altına kaydedin. | şablonda yok |
| SR-26 | The deployment has a documented, rehearsed rollback step, including how schema migrations are reversed or kept compatible. | manual | Geri alınabilir ya da geriye uyumlu göçler; bir geri dönüş (rollback) çalışma kılavuzu (runbook). | Yok; kılavuzu ve prova tarihini `manual.SR-26` altına kaydedin. | şablonda yok |

`shipready.json` içindeki 17 `test` satırının eşlemesi şöyle görünür (dotnet-react):

```json
"controls": {
  "SR-07": { "test": "User_cannot_read_or_change_another_users_account", "file": "tests/App.Tests/Security/AuthorizationTests.cs" }
}
```

## 5. SR satırı olmayan ek kontroller

Bir paket bunları da içermelidir. SR ID'leri olmadığı için hiçbir şey eşlenmez ama testler kalır.

| Kontrol | Güvenli varsayılan | dotnet-react testi |
| --- | --- | --- |
| Çerez oturumları için CSRF | Durum değiştiren her istekte başlıkta antiforgery tokenı | `AuthenticationTests.cs` :: `State_changing_request_without_antiforgery_token_is_rejected` |
| Hesap varlığının sızmaması (account enumeration) | Giriş ve kayıt, hesap olsa da olmasa da aynı yanıtı verir | `AuthenticationTests.cs` :: `Registering_an_existing_email_answers_like_a_new_registration` |
| Veritabanında en az yetki (least privilege) | İki rol: göçleri ayrı bir adım olarak çalıştıran sahip rolü ve uygulamanın bağlandığı çalışma rolü (yalnızca DML, DDL yok, denetim tablosunda UPDATE ve DELETE yok) | `AuditTests.cs` :: `Runtime_database_role_cannot_run_ddl`, `Runtime_database_role_cannot_change_or_delete_audit_rows` (ADR 0003, `db/init/01-roles.sh`) |
| Katmanlama | Alan katmanı hiçbir şeye bağımlı değildir | `ArchitectureTests.cs` |

## 6. CI ve Dependabot bağlantısı

`ci/ci.yml`: `core/ci/ci.template.yml` ile başlayın ve yalnızca `build-test` işini ve
`dockerfile` girdisini değiştirin.

1. Araç zinciri kurulum adımlarını `actions/checkout` sonrasına ekleyin; her action tam bir commit
   SHA ile sabitlenir, sürüm yorumda yazılır (`uses: actions/setup-node@<40 karakter sha> # v7.2.0`).
   Araç destekliyorsa araç zinciri sürümünü şablondaki bir dosyadan alın (`global.json`,
   `.nvmrc`, `.python-version`, `go.mod`).
2. Kilit dosyalarına göre anahtarlanmış önbellekler ve kilitli kipte bir kurulum adımı ekleyin.
3. Build, Lint ve Test adımları `run-project-command.sh` çağırmaya devam etsin;
   `SHIPREADY_REQUIRE_COMMAND: "1"` kalsın.
4. Göç kayması denetimini testlerden sonra bir adım olarak ekleyin.
5. `security` işinde `dockerfile:` değerini servis Dockerfile'ına ayarlayın; imaj derlenir ve Trivy
   ile taranır. Yığın konteyner yayınlamıyorsa boş bırakın.
6. En üstte `permissions: {}`, her işte `contents: read` kalsın; bir adım gerektirmedikçe başka
   yetki eklemeyin. `ci-ok` son iş olarak kalsın; yeni her işi onun `needs` listesine ekleyin.

`ci/dependabot.yml`: `core/ci/dependabot.yml` ile başlayın ve her paket ekosistemi için bir kayıt
ekleyin (örneğin `directory: /web` ile `npm`, `pip`, `maven`, `gomod`, `nuget`,
`docker-compose`), her biri `cooldown: default-days: 7` ile.

Preflight Semgrep'i her zaman `p/default` ile çalıştırır. Yığın daha fazla kural istiyorsa CI'da
`semgrep-config` verin ve paket README dosyasında belirtin.

## 7. Kabul ölçütü ve sabotaj denetimi

Bir paket, ondan üretilmiş ve hiç değiştirilmemiş bir projede ikisi de sağlandığında kabul
edilir (`scripts/new-project.ps1 -Path <klasör> -Stack <ad>` ya da first-run sonrası
`scripts/export-template.ps1 -Stack <ad>` çıktısı):

1. **Yeni proje geçer.** `preflight.ps1` ve `preflight.sh` ikisi de 0 ile çıkar ve yalnızca
   `manual` satırlar (SR-24, SR-25, SR-26) kalır; diğer her satır `pass` olur (ya da gerçek bir
   gerekçeyle `not-applicable`).
2. **Sabotaj denetimi: tek bir kontrolü kaldırmak bir testi düşürür.** Her kontrol için: kontrolü
   kodda (testte değil) kaldırın ya da devre dışı bırakın, `test` komutunu çalıştırın, eşlenmiş
   testin başarısız olduğunu ve preflight'ın gereksinimi `fail` olarak raporladığını görün, sonra
   kodu geri alın.

Üretilmiş projede bir sabotaj turu:

```bash
# 1. bir kontrolü kaldırın, örneğin HSTS (dotnet-react: ApiPipeline.cs içindeki app.UseHsts() satırını silin)
# 2. önce yalnızca eşlenmiş testi, sonra bütün takımı çalıştırın
dotnet test --solution App.slnx -- --filter-method "*Http_is_redirected_and_https_responses_send_hsts"
pwsh .shipready/scripts/preflight.ps1      # FAIL bekleyin; SR-13 başarısız satırlar arasında olmalı
# 3. geri alın
git checkout -- .
```

En az SR-04 (yedek politikayı kaldırın), SR-07 (sahip filtresini çıkarın), SR-12 (sınırlayıcıyı
kaldırın), SR-13 (HSTS'yi kaldırın) ve SR-17 (denetim kaydını kaldırın) için yapın; yeni bir
pakette her `test` satırı için yapın. Kontrolü gittiği halde hâlâ geçen bir test, o kontrolün
testi değildir: testi düzeltin.

## 8. Yapılmayacaklar

- Hiçbir dosyaya sır koymayın: kod, yapılandırma, compose dosyaları, test verileri (fixtures),
  belgeler ve commit mesajları dahil. Yerel sırları çalışma ağacının dışında üretin; testler
  kendi sırlarını üretir.
- Derleme geçsin diye bir testi zayıflatmayın, atlamayın ya da silmeyin; bir gereksinimi onu
  denetlemeyen bir teste eşlemeyin.
- Kimlik için sabit ya da paylaşılan API anahtarı kullanmayın; istemci koduna asla anahtar ya da
  token koymayın.
- API belgelerini, hata ayıklama sayfalarını ve geliştirici hata sayfalarını geliştirme dışında
  açmayın.
- Uygulamanın veritabanına sahip (owner) ya da süper kullanıcı olarak bağlanmasına izin vermeyin;
  uygulama başlarken göç çalıştırmayın.
- Eksik bir kontrolü gizlemek için gereksinimi `notApplicable` yapmayın; gerekçe o yığın için
  doğru olmalıdır.
- Hiçbir şeyi `latest` ya da kayan bir etikete sabitlemeyin; sabitlenmemiş GitHub Actions
  eklemeyin.
- Paketin içinde core dosyalarını değiştirmeyin; düzeltmeyi `core/` içinde yapın ki her paket
  alsın.

## 9. Paket üreten bir yapay zeka asistanı için kontrol listesi

1. `requirements.md`, bu rehber ve referans olarak dotnet-react paketini okuyun.
2. SR-07, SR-10, SR-11 ve SR-17'yi çalıştıran en küçük gerçek alanla `stacks/<ad>/template/`
   oluşturun (kullanıcılara ait iki kaynak ve çok adımlı bir işlem yeterlidir).
3. 4. bölümdeki her güvenli varsayılanı ve 5. bölümdeki ek kontrolleri uygulayın.
4. Her `test` satırı için adı belli bir test yazın; her birini `shipready.json` `controls`
   altında eşleyin.
5. `commands` değerlerini (2. bölüm) ekleyin ve her birini hem bash hem PowerShell 7 içinde
   deneyin.
6. Yerelde sır gerekiyorsa `scripts/setup-secrets.ps1` ve `.sh` ekleyin.
7. `ci/ci.yml`, `ci/dependabot.yml` (6. bölüm), şablonun `CLAUDE.md`, `SPEC.md`, `README.md`
   dosyalarını ve gereksinim haritalı paket `README.md` dosyasını yazın.
8. Commit edin, bir proje üretin, iki preflight'ı da çalıştırın, sonra sabotaj denetimini yapın
   (7. bölüm).
9. Dürüstçe raporlayın: ne geçti, ne `manual`, neyi çalıştıramadınız. Çalıştırmadığınız bir
   denetim için asla geçti demeyin.
