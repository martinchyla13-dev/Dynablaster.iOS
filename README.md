# Dyna Blaster pro iPhone

Nativní aplikace pro iPhone s iOS 15 a novějším spouští původní DOS verzi Dyna Blaster v portu iDOS založeném na DOSBoxu 0.74-3. Grafiku, hudbu i herní pravidla zajišťují vaše původní herní soubory. DOSBox používá interpretační jádro a po importu hra běží offline.

## Import a hraní

1. V aplikaci Soubory připravte rozbalenou složku DOS verze hry. Soubor `DYNA.EXE` musí být přímo v ní, společně s ostatními soubory vaší kopie hry.
2. Otevřete aplikaci, vyberte **Importovat složku hry** a označte připravenou složku. Aplikace vytvoří vlastní lokální kopii.
3. Klepněte na **Hrát**. V plovoucím režimu položte prst do levé části obrazu a táhněte. Páčka se objeví pod prstem a při uvolnění zmizí. Dalšími prsty můžete držet nebo opakovaně mačkat **Bomba** (mezerník) a **Odpálit** (mapovatelná klávesa).
4. Úchyt nahoře lze klepnutím nebo tahem otevřít a zavřít. Lišta obsahuje **Pauza**, **Heslo**, **Enter**, **Esc** a **Nastavení**. Hra se pozastaví i při přechodu aplikace do pozadí.
5. Kód zobrazený hrou si uložte přes **Heslo**. Pro pokračování otevřete ve hře položku **PASSWORD**, použijte **Heslo → Zadat do hry** a potvrďte přes Enter podle nabídky hry. Dodávaný DOSBox nepodporuje uložení úplného stavu emulace a aplikace takové snímky neukládá.

## Ovládání a rozložení

- Nastavení nabízí plovoucí joystick, pevnou páčku nebo šipky. Nové instalace začínají plovoucím joystickem a roztažením na celou bezpečnou plochu. Režim 4:3 je dostupný v nabídce herního obrazu. Oba režimy zobrazují celý výstup emulátoru.
- V **Upravit rozložení** přetáhněte jednotlivé prvky do požadované polohy. **Výchozí rozložení** vrátí jejich původní velikosti a umístění. Plovoucí joystick vzniká v místě dotyku. Jeho aktivní oblast lze rozšířit nebo zúžit a polohu pevné páčky lze nastavit samostatně.
- Bluetooth ovladač s rozšířeným profilem Apple GameController používá směrový kříž nebo levou páčku k pohybu. Tlačítko A pokládá bombu, B odpaluje, X odpovídá Enteru, Y klávese Esc a Menu přepíná pauzu. V nastavení lze při připojení ovladače skrýt dotykové ovládání.
- Nastavení velikosti, neprůhlednosti, citlivosti, mrtvé zóny, výchylky, haptiky i hlasitosti se ukládá v zařízení. Nulová neprůhlednost joysticku skryje kresbu páčky a ponechá její aktivní oblast.

## Sestavení a instalace

GitHub Actions spouští workflow **iOS IPA** na macOS. Po úspěšném běhu stáhněte artefakt **DynaBlaster-AltStore-Classic**, rozbalte jej a vyberte `DynaBlaster.ipa` v AltStore Classic přes **My Apps → +**. IPA je určeno k podepsání a instalaci pomocí AltStore Classic a AltServeru. Instalace a obnova podpisu mají vlastní požadavky AltStore. Po instalaci a importu souborů samotná hra síť nepotřebuje. Při aktualizaci přes AltStore zachovejte stejnou instalaci a identitu podepisování. Importované soubory jsou v úložišti aplikace.

Při lokálním sestavení otevřete `dospad.xcodeproj`, zvolte schéma **iDOS** a cílové zařízení iPhone.

## Licence

Zdrojový kód projektu vychází z DOSPadu/iDOS a DOSBoxu. Informace o GPLv2 jsou v [LICENSE](LICENSE), původní oznámení v [Resources/COPYRIGHT.TXT](Resources/COPYRIGHT.TXT) a licence SDL v [SDL/COPYING](SDL/COPYING).

Původní obrázky a zvuky uživatelského rozhraní iDOS v repozitáři jsou chráněné autorským právem a určené pro osobní použití. K jejich redistribuci je potřeba písemné povolení. Sestavená aplikace používá ovládací prvky UIKit. Herní soubory Dyna Blaster dodává uživatel ze své oprávněné kopie.

## Diagnostika a regresní testy iOS 3.7

V aplikaci Console na Macu lze při připojeném iPhonu filtrovat zprávy podle `DynaHealth`. Hodnoty `DOS`, `VGA`, `UI` a `audio` vyjadřují stáří poslední události v milisekundách. Hodnota `-1` znamená, že signál zatím nepřišel. Ve statické scéně může být poslední změna VGA starší. `state` má hodnotu 1 při startu, 2 za běhu a 3 po ukončení. `pause` označuje požadavek na pauzu a `waiting` potvrzení emulačním vláknem. Záznam uvádí také délku fronty, počet předaných a zahozených akcí, časovače, výpadky PCM a obnovy výstupu.

Automatické testy při sestavení IPA používají skutečný kód klávesnice a časovačů DOSBoxu s hostitelskou simulací čtení portu 0x60. Produkční plánovač vstupů a PCM kruhový buffer lze zkoušet delším během.

```sh
c++ -std=c++14 -O2 -pthread tests/dyna_io_test.cpp -o /tmp/dyna_io_test
/tmp/dyna_io_test 1808
```

Workflow **iOS Simulator DOS smoke** sestavuje samostatný testovací program z `tests/dyna_input_probe.s`. Sonda v režimu VGA zaznamenává skutečné kódy kláves a po Esc ukončí DOS relaci. Sestavený IPA pro AltStore sondu ani ovladač automatických testů simulátoru neobsahuje.

## Ovládání bomb a fotografie v iOS 3.8

Nastavení **Bomba** a **Odpálit** nabízí pulzy 50, 100, 200 a 500 ms. Výchozí hodnoty jsou 100 a 200 ms. Nové instalace mají jako odpalovací klávesu levý Ctrl podle Androidu. Aktualizace s importovanou hrou zachová dosavadní levý Alt, dokud klávesu nezměníte. **Otevřít DOS klávesnici** umožní vyzkoušet levý Alt, pravý Alt, levý Ctrl, mezerník a Enter. **Exportovat diagnostiku** otevře sdílení souboru s nedávnými událostmi bez obsahu hesla.

Hru lze importovat jako složku nebo ZIP s jednou složkou obsahující `DYNA.EXE`. **Vlastní vzhled bomby** ukládá kruhový ořez z Fotek nebo Soubory. Tlačítko a fotka na mapě se zapínají samostatně. Pro kalibraci položte bombu, ustupte, otevřete nastavení a klepněte přibližně na bombu a shodný prázdný podklad. Oba výřezy používají stejnou velikost. Mapa se dá přiblížit a posouvat. Rozměr a posun mřížky lze doladit. Pro blikající fáze uložte samostatné vzorky. Náhrada se vykresluje v hostitelském obrazu při shodě celého políčka. Nový import vyčistí kalibraci pro předchozí kopii hry.
