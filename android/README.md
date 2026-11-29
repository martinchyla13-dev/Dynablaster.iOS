# Dyna Blaster pro Android

Verze 1.0 pro Android 10 a novější. Balíček má identifikátor
`com.martinchyla13.dynablaster`. Projekt používá DOSBox 0.74-3 z iOS větve
3.6 na commitu `37a8d2b89f3fd48bd550fc3ab28075c09b24911b`. Hra běží offline.

## Import a hraní

1. Z vlastní kopie hry vyberte složku nebo ZIP archiv se souborem `DYNA.EXE`
   a ostatními herními soubory. U archivu může být hra v podsložce.
2. Aplikace data zkopíruje do interního úložiště a spustí hru. Při dalším
   otevření načte uloženou kopii.
3. Položte prst do levé části herního obrazu a táhněte. Dalším prstem můžete
   použít **Bomba** (mezerník) nebo **Odpálit** (výchozí levý Ctrl). K dispozici jsou i pevná
   páčka a klasické šipky.
4. Šipka uprostřed horní hrany otevírá **Pauza**, **Heslo**, **Enter**, **Esc**
   a **Nastavení**. Pro zadání uloženého hesla otevřete ve hře obrazovku
   **PASSWORD**, v aplikaci zvolte **Heslo → Zadat do hry** a potvrďte klávesou Enter.
5. Nastavení obsahuje rozložení, zvuk, poměr stran a restart hry. Na ovladači
   se používá směrový kříž nebo levá páčka, A pro bombu, B pro odpálení,
   X pro Enter, Y pro Esc a Start pro pauzu.

## Sestavení a testy

Použijte JDK 17, Gradle 8.13, Android SDK 36, Build Tools 36.0.0, NDK
28.2.13676358 a CMake 3.22.1. Gradle podepíše ladicí sestavení ladicím klíčem.

```sh
cd android
gradle :app:assembleDebug :app:assembleDebugAndroidTest
tests/verify-apk.sh app/build/outputs/apk/debug/app-debug.apk
tests/run-smoke.sh
```

Poslední příkaz počítá s připojeným emulátorem Androidu 16 a čistí data
testované aplikace. DOS program vzniká ze zdrojového souboru
`tests/input-demo.s` pomocí GNU binutils a Pythonu 3. Je součástí pouze
testovacího APK. Barevné pruhy se mění po přijmutí kláves v emulovaném DOSu.
Program zároveň generuje tón PC speakeru, který sonda sleduje na výstupu
mixéru AAudio. Workflow **Android APK** publikuje instalační APK a záznamy
testu včetně Logcatu.

APK obsahuje knihovny pro ARM64, ARMv7 a x86-64. Ověřovací skript testuje
podpis, ZIP zarovnání a zarovnání segmentů ELF na 16 KiB. Vlastní ikona
Android portu je v `app/src/main/res/drawable/ic_dyna.xml`.

## Licence

Zdroj DOSBoxu a jeho úprav podléhá GPLv2 nebo novější verzi. Balíček dodává
licenční texty z [LICENSE](../LICENSE), [SDL/COPYING](../SDL/COPYING) a
[Resources/COPYRIGHT.TXT](../Resources/COPYRIGHT.TXT). Emulace SN76496 a SAA1099
jsou dostupné pod [BSD 3-Clause](licenses/MAME-BSD-3-Clause.txt).

## Diagnostika hraní

Od sestavení 5 je pro dálkový odpal výchozí levý Ctrl. Mapování lze změnit v nastavení. Při sebrání herního
detonátoru čekají bomby na ruční odpal. Klávesnici DOSu dostává stisk i
uvolnění zvolené klávesy a samostatné vstupy pro směr a mezerník. Testovací program
sleduje přijaté kódy přímo v obsluze přerušení DOS klávesnice.

Logcat pod značkou `DynaHealth` průběžně zaznamenává stáří odezvy hlavního
vlákna, zobrazeného a vyrobeného snímku, obsluhy DOS smyčky a počty časovačů, vstupů,
výpadků bufferu, zvukových callbacků a velikost nativní haldy. Při pauze
signalizuje `waiting=1` očekávané čekání DOSu. Statický herní obraz může
zvýšit stáří snímku při běžící smyčce DOSu. Značka `DynaAudio` hlásí
odpojení a obnovení zvukového výstupu. AAudio otevírá a obnovuje vlastní
vlákno, aby změny zvukové trasy nezdržely emulaci.

GitHub Actions spouští nejméně třicet minut opakovaných dotyků v emulátoru.
Test střídá dlouhé držení směru, pokládání a odpal, nabídku s pauzou,
přechod na pozadí a dočasné odpojení zvukového výstupu v ladicím sestavení.

## Fotografie na herní ploše

V **Nastavení → Vlastní vzhled bomby** vyber fotografii a ulož kruhový ořez.
Polož bombu, ustup z jejího políčka a dej pauzu. Pak ve stejném nastavení
zvol **Naučit stav bomby**. Klepni přibližně na bombu a na prázdné políčko
se stejným podkladem. Mapa se dá přiblížit a posunout. Pokud odhad mřížky
nesedí, volba **Doladit** upraví velikost i posun mřížky. Před uložením
zkontroluj oba výřezy a náhled výsledku. Další fáze blikání přidáš stejným postupem. Na nový import
herních souborů potřebuješ novou kalibraci.

DOSBox posílá hotové snímky VGA. Aplikace porovnává celé políčko v naučené mřížce. Toleruje rozdíl do čtyř úrovní
v každém barevném kanálu a v každém pixelu. U shody obnoví zobrazený prázdný podklad a vykreslí
fotografii. Nepoznané fáze, jiný podklad a překryté objekty zůstávají
vykreslené DOSBoxem. Nastavení **Použít ve hře** a **Použít jako tlačítko**
fungují samostatně a ukládají se s fotografií a vzorky do interního úložiště.
