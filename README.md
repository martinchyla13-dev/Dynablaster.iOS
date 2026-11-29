# Dyna Blaster pro iPhone

Nativní aplikace pro iPhone s iOS 15 a novějším spouští původní DOS verzi Dyna Blaster v portu iDOS založeném na DOSBoxu 0.74-3. Grafiku, hudbu i herní pravidla zajišťují vaše původní herní soubory. DOSBox používá interpretační jádro a po importu hra běží offline.

## Import a hraní

1. V aplikaci Soubory připravte rozbalenou složku DOS verze hry. Soubor `DYNA.EXE` musí být přímo v ní, společně s ostatními soubory vaší kopie hry.
2. Otevřete aplikaci, vyberte **Importovat složku hry** a označte připravenou složku. Aplikace vytvoří vlastní lokální kopii.
3. Klepněte na **Hrát**. V plovoucím režimu položte prst do levé části obrazu a táhněte. Páčka se objeví pod prstem a při uvolnění zmizí. Dalšími prsty můžete držet nebo opakovaně mačkat **Bomba** (mezerník) a **Odpálit** (Alt).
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
