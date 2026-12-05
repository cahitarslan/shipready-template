[English](README.md) | Türkçe

# Yeni proje (shipready, teknolojiden bağımsız)

Bu depo, teknolojiden bağımsız shipready şablonundan (template) oluşturuldu. İçinde shipready
çekirdeği (core) hazır gelir: SR-01 ile SR-26 arası gereksinimler, Claude Code ayarları ve
kancaları (hooks), git kancaları, CI güvenlik iş akışı (workflow) ve preflight puanı. Uygulama
kodu ve dil araç zinciri (toolchain) henüz yok: yığını (stack) siz seçersiniz.

Aşağıdaki adımlar bitince bu README dosyasını kendi projenizinkiyle değiştirin.

## "Use this template" sonrasında hemen

1. **Depoyu klonlayın ve first-run çalıştırın** (git, bash, gitleaks ve lefthook gerekir;
   "Gereksinimler" bölümüne bakın):

   ```bash
   pwsh .shipready/scripts/first-run.ps1      # PowerShell 7
   bash .shipready/scripts/first-run.sh       # bash / Git Bash
   ```

   Betik git kancalarını kurar (`lefthook install`), tanımlandıklarında `commands.install`
   komutunu ve `scripts/setup-secrets.*` betiğini çalıştırır, hâlâ yer tutucu (placeholder) olan
   alanları listeler. Her yeni makinede ve her klonda yeniden çalıştırın; tekrar çalıştırmak
   güvenlidir.

2. **`SPEC.md` dosyasını doldurun** (sorun, roller, her rolün asla yapmaması gereken şeyler) ve
   **`CLAUDE.md` dosyasını doldurun** (komutlar, klasör yapısı, proje notları). `LICENSE`
   içindeki hak sahibini güncelleyin ya da lisansı değiştirin.

3. **`shipready.json` içindeki komutları girin.** Hâlâ `<...>` gibi görünen her değer
   tanımlanmamış sayılır. `build`, `lint` ve `test` zorunludur; `format` ve `install`
   isteğe bağlıdır. Her komut hem bash içinde (git kancaları, CI, Claude Code Stop kancası) hem de
   PowerShell 7 içinde (`preflight.ps1`, `first-run.ps1`) çalışır. Bu yüzden ikisinde de çalışan
   komutlar seçin: `npm test`, `dotnet test`, `go test ./...` veya `uv run pytest` gibi.

4. **Her gereksinime adı belli bir test eşleyin**: `shipready.json` içinde `controls` altında,
   `.shipready/requirements.md` dosyasındaki Proof sütununda `test` geçen her gereksinim için
   bir kayıt (`{ "SR-07": { "test": "<testin tam adı>", "file": "<test dosyasının yolu>" } }`).
   Test, koruduğu kontrol kaldırıldığında başarısız olmalıdır. Projenizde gerçekten olamayacak
   bir gereksinimi gerçek bir gerekçeyle `notApplicable` altına yazın. SR-24 ile SR-26 için
   kanıtı `manual` altına kaydedin.

5. **Preflight çalıştırın:**

   ```bash
   pwsh .shipready/scripts/preflight.ps1      # ya da: bash .shipready/scripts/preflight.sh
   ```

   3. ve 4. adımlar bitene kadar sonuç **FAIL** olur: yer tutucu komutlar ve eşlenmemiş testler
   hiçbir zaman geçti (pass) sayılmaz. Betik, her gereksinim için bir satır içeren
   `preflight-report.md` dosyasını yazar.

6. **GitHub tarafında:** `.github/workflows/ci.yml` içindeki `build-test` işine araç zinciri
   kurulum adımlarınızı ekleyin (action sürümleri commit SHA ile sabitlenmiş olsun), konteyner
   yayınlıyorsanız `dockerfile` girdisini doldurun, paket ekosistemlerinizi
   `.github/dependabot.yml` dosyasına ekleyin ve varsayılan dalda tek zorunlu durum kontrolü
   (required status check) olarak `ci-ok` seçin.

## Yığını yazmak

Bu depoyu belirli bir teknoloji için varsayılan olarak güvenli bir projeye çevirmek için yığın
paketi rehberini (stack pack guide) izleyin:
[.shipready/docs/STACK-PACK-GUIDE.tr.md](.shipready/docs/STACK-PACK-GUIDE.tr.md). Rehber her
gereksinim için güvenli varsayılanı ve yazılacak testi örnekle verir. Bir yapay zeka kodlama
asistanına talimat olarak da verilebilir.

## Ne nerede

| Yol | Sahibi | Ne |
| --- | --- | --- |
| `.shipready/` | shipready | Gereksinimler, bitti tanımı, preflight, first-run, yığın paketi rehberi, `VERSION` |
| `.claude/hooks/`, `.claude/agents/security-reviewer.md` | shipready | Claude Code kancaları ve salt okunur güvenlik inceleyicisi |
| `.github/workflows/shipready-security.yml` | shipready | Yeniden kullanılabilir güvenlik iş akışı (gitleaks, Semgrep, Trivy, hadolint) |
| `.claude/settings.json`, `lefthook.yml`, `.github/workflows/ci.yml`, `.github/dependabot.yml` | bu proje | shipready kopyası olarak başlar; genişletin |
| `CLAUDE.md`, `SPEC.md`, `shipready.json`, `docs/adr/` | bu proje | Talimatlarınız, şartnameniz, komutlarınız ve kararlarınız |

shipready'nin sahibi olduğu dosyaları düzenlemeyin: daha yeni bir çekirdek onları değiştirir.
`.shipready/VERSION` bu dosyaların hangi shipready commit'inden geldiğini kaydeder. Güncellemek
için shipready deposunun daha yeni bir sürümünü alın ve onun
`scripts/sync-core.ps1 -Project <bu klasör>` (ya da `scripts/sync-core.sh <bu klasör>`)
betiğini çalıştırın, sonra `git diff` çıktısını inceleyip commit edin.

## Gereksinimler

- git, bash (Windows'ta Git Bash), `.ps1` betikleri için PowerShell 7
- PATH üzerinde [gitleaks](https://github.com/gitleaks/gitleaks) ve
  [lefthook](https://github.com/evilmartians/lefthook) (Windows:
  `winget install --id Gitleaks.Gitleaks -e` ve `winget install --id evilmartians.lefthook -e`,
  ardından yeni bir terminal açın)
- preflight'ın çalıştırdığı Semgrep, Trivy ve hadolint imajları için Docker
- bash betiklerinin `shipready.json` okuyabilmesi için jq, Python veya Node
