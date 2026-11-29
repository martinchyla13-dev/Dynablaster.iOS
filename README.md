# Dyna Blaster pro iPhone

Nativní aplikace pro iPhone s iOS 15 a novějším spouští původní DOS verzi Dyna Blaster v portu iDOS založeném na DOSBoxu 0.74-3. Grafiku, hudbu i herní pravidla zajišťují vaše původní herní soubory. DOSBox používá interpretační jádro a po importu hra běží offline.

## Import a hraní

1. V aplikaci Soubory připravte rozbalenou složku DOS verze hry. Soubor `DYNA.EXE` musí být přímo v ní, společně s ostatními soubory vaší kopie hry.
2. Otevřete aplikaci, vyberte **Importovat složku hry** a označte připravenou složku. Aplikace vytvoří vlastní lokální kopii.
3. Klepněte na **Hrát**. Na šířku ovládáte pohyb joystickem vlevo. Druhým prstem můžete současně stisknout **Bomba** (mezerník) nebo **Odpálit** (Alt). Tlačítka ↵ a Esc slouží k ovládání nabídek. V **Nastavení ovládání** na úvodní obrazovce nebo přes ozubené kolo ve hře lze upravit velikost, neprůhlednost a citlivost joysticku nebo přejít na šipky. Nastavení se ukládá automaticky.
4. **Pauza** zastaví emulaci i zvuk. Emulace se pozastaví také při přepnutí do jiné aplikace.
5. Kód zobrazený hrou můžete uložit přes **Heslo**. Až budete chtít pokračovat, otevřete ve hře položku **PASSWORD**, klepněte na **Heslo → Zadat do hry** a potvrďte pomocí ↵ podle nabídky hry. Dodávaný DOSBox neumí ukládat celý stav rozehrané úrovně.

## Sestavení a instalace

GitHub Actions spouští workflow **iOS IPA** na macOS. Po úspěšném běhu stáhněte artefakt **DynaBlaster-AltStore-Classic**, rozbalte jej a vyberte `DynaBlaster.ipa` v AltStore Classic přes **My Apps → +**. IPA je určeno k podepsání a instalaci pomocí AltStore Classic a AltServeru. Instalace a obnova podpisu mají vlastní požadavky AltStore. Po instalaci a importu souborů samotná hra síť nepotřebuje. Při aktualizaci přes AltStore zachovejte stejnou instalaci a identitu podepisování. Importované soubory jsou v úložišti aplikace.

Při lokálním sestavení otevřete `dospad.xcodeproj`, zvolte schéma **iDOS** a cílové zařízení iPhone.

## Licence

Zdrojový kód projektu vychází z DOSPadu/iDOS a DOSBoxu. Informace o GPLv2 jsou v [LICENSE](LICENSE), původní oznámení v [Resources/COPYRIGHT.TXT](Resources/COPYRIGHT.TXT) a licence SDL v [SDL/COPYING](SDL/COPYING).

Původní obrázky a zvuky uživatelského rozhraní iDOS v repozitáři jsou chráněné autorským právem a určené pro osobní použití. K jejich redistribuci je potřeba písemné povolení. Sestavená aplikace používá ovládací prvky UIKit. Herní soubory Dyna Blaster dodává uživatel ze své oprávněné kopie.
