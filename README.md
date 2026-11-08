# Binoculars

Lengva Swift / AppKit nuotraukų peržiūros programa Intel ir Apple Silicon Mac
kompiuteriams. Minimalus macOS reikalavimas — **15.0**, taigi palaikoma ir **15.8**.
Nenaudoja macOS nuotraukų dekoderių: JPEG/PNG iškoduoja `stb_image`, WebP —
`libwebp`, AVIF — `libavif` su programiniu `libaom` AV1 dekoderiu.

## Greita pradžia

Reikia Xcode Command Line Tools su Swift 6+ ir `python3` arba CMake 3.22+.
Jei įrankių nėra: `xcode-select --install`.

```sh
make build                   # Release programa šio Mac architektūrai
make run                     # Atidaryti programą
make run IMAGE="/kelias/nuotrauka.avif"
make test                    # Dekoderių ir aplanko navigacijos testai
make universal               # Viena .app abiem: Intel + Apple Silicon
make verify                  # Bundle, parašas ir dinaminės priklausomybės
```

Rezultatas: **`dist/Binoculars.app`**. Jį galima perkelti į Applications.
Universal build turi abi architektūras viename faile; gavėjo kompiuteryje
Homebrew, Swift ar kitos papildomos bibliotekos nereikalingos.
Pirmasis build atsisiunčia patikrintų kontrolinių sumų C šaltinius ir, jei reikia,
lokalų CMake bei NASM (Intel CPU SIMD kodui) į `.tools`; priklausomybių kompiliavimas gali užtrukti kelias minutes.
Vėlesni build naudoja vietinį cache.

Jei keiti kodą: `make debug`, tada `make run`. `make run` paleidžia jau sukurtą
programą, todėl po pakeitimų ją reikia iš naujo subuildinti ir uždaryti seną procesą.
`make clean` pašalina programos build failus ir `dist`, tačiau išlaiko dekoderių cache.

## Naudojimas

- `⌘O` arba aplanko mygtukas: pasirinkti vieną nuotrauką.
- Finder → **Open With → Binoculars**, failo nutempimas į langą arba komanda viršuje.
- Atidarius failą, programa surenka palaikomus to paties aplanko failus ir surikiuoja
  natūralia tvarka: `photo2` prieš `photo10`.
- `←` / `→` arba įrankių juostos rodyklės: ankstesnė / kita nuotrauka.
  Tarpas taip pat pereina pirmyn. Aplanko galuose navigacija sustoja.
- `⌃⌘F`, dvigubas paspaudimas ant nuotraukos arba viso ekrano mygtukas: full screen.
  `Esc` grąžina iš viso ekrano, jei nuotrauka nėra priartinta.
- Vienas paspaudimas ant nuotraukos: **100 %** ties paspausta detale.
  Laikyk kairį pelės mygtuką ir tempk, kad pastumtum priartintą vaizdą.
  Pakartotinis paspaudimas arba `Esc` grąžina visą nuotrauką. Navigacija į kitą
  nuotrauką taip pat grąžina bendrą vaizdą.
- 100 % reiškia vieną originalo pikselį vienam fiziniam ekrano pikseliui,
  įskaitant Retina ir išorinius ekranus. Originali raiška užkraunama fone tik
  priartinus; kol kraunama, rodoma padidinta peržiūra ir būsenos pranešimas.
- `⌘D` arba pusiau užpildyto apskritimo mygtukas: 220 ms fade įjungimas / išjungimas.
  Pasirinkimas išsaugomas. macOS Reduce Motion automatiškai išjungia fade.

## CPU kelias ir ribos

Failai iškoduojami vienoje foninėje eilėje. AV1 dekoderis naudoja CPU SIMD
instrukcijas su procesoriaus galimybių patikra; senesniems Intel parenkamas
palaikomas instrukcijų rinkinys. Nenaudojami ImageIO, Quick Look,
Core Image, Metal ar VideoToolbox. CPU bitmap kontekstas sumažina dideles nuotraukas
iki 3200 px ilgesnės kraštinės; atmintyje saugoma dabartinė peržiūra ir tik perėjimo
metu — ankstesnė. Priartinus papildomai laikoma viena originalios raiškos
nuotrauka; grįžus į bendrą vaizdą arba pakeitus failą ji atlaisvinama. Didelių
originalų užkrovimas gali trumpam naudoti daugiau CPU ir atminties.
Nuolatinio animacijos ciklo ar neriboto cache nėra.

Sąsaja yra native AppKit, vaizdas piešiamas ne layer-backed NSView per CoreGraphics.
Galutinį langą vis tiek komponuoja macOS WindowServer. Tai gali padėti apeiti
sisteminio dekoderio / GPU kelią, bet nėra garantija, kad bus išspręstos visos
OpenCore Legacy Patcher ar vaizdo tvarkyklių problemos. Patikrink paveiktame Mac;
jei fade kelia problemų, išjunk jį su `⌘D`.

Pirmoji versija skirta **statinėms JPEG, PNG, AVIF ir WebP nuotraukoms**;
papildomai priima BMP ir TGA. HEIC, TIFF, RAW, GIF ir animacijų atkūrimas neįtraukti.
Animuoti WebP / AVIF failai gali būti atmesti. JPEG ir WebP EXIF orientacija bei
AVIF crop / rotation / mirror transformacijos taikomos prieš rodymą.
Įdėtieji ICC profiliai ir HDR tone mapping kol kas nepalaikomi: peržiūra yra 8-bit
SDR sRGB, todėl plataus spalvų diapazono / HDR nuotraukų spalvos gali skirtis.

Failo riba — 128 MiB, iškoduoto vaizdo — 64 megapikseliai ir 32768 px kraštinė.
Tai riboja atminties sąnaudas, bet labai didelių failų dekodavimo metu vis tiek gali
prireikti šimtų MiB ar, didelių AVIF atveju, daugiau nei 1 GiB. Sugadinti failai parodo klaidą; rodyklėmis galima eiti toliau.
Aplanko sąrašas yra momentinė kopija: pridėjus failų, atidaryk nuotrauką dar kartą.

## Darbo aplinka

```text
Sources/Binoculars/       AppKit langas, toolbar, failų atidarymas ir navigacija
Sources/ViewerCore/       Testuojama aplanko ir vaizdo paruošimo logika
Sources/CImageDecoder/    CPU dekoderių C jungtis ir vendored stb_image
Tests/ViewerCoreTests/    Testai ir maži tikri formatų pavyzdžiai
Resources/Info.plist      macOS app / dokumentų registracija
scripts/                 Priklausomybės, build, run, test, bundle patikra
AGENTS.md                Programavimo ir patikrinimo taisyklės agentams
```

Projektas naudoja Swift Package Manager; nėra būtino Xcode projekto. Galima
atidaryti `Package.swift` Xcode (pirmiausia `./scripts/deps.sh`). Git saugomas tik
programos kodas, testai ir fiksuotų versijų priklausomybių instrukcijos.
`AGENTS.md` yra standartinis agentų instrukcijų failas (macOS įprastai nėra jautri
failų pavadinimų raidžių dydžiui).

Build yra pasirašomas vietiniu ad-hoc parašu. Jis neturi Developer ID ir nėra
notarizuotas; platinimui reikės atskiro pasirašymo / notarizavimo proceso.
Licencijos ir dekoderių versijos: [THIRD_PARTY.md](THIRD_PARTY.md).
Testai vykdomi atskiru mažu Swift testų runneriu, todėl jiems nereikia Xcode
XCTest ar Swift Testing modulių. `make test` grąžina klaidos kodą, jei bent vienas
patikrinimas nepraeina.

Rankinio tikrinimo scenarijai: [docs/MANUAL_TESTS.md](docs/MANUAL_TESTS.md).

Jei Apple Command Line Tools atnaujinimas paliko dvi `SwiftBridging` modulio
kopijas, build scenarijai tai aptinka ir pritaiko vietinį kompiliatoriaus VFS
overlay `.cache/toolchain`. Sisteminiai Apple įrankių failai nekeičiami.
