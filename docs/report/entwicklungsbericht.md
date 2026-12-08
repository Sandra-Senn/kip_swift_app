# Entwicklungsbericht — Unhinged (KIP Mini-Challenge)

> **Status:** done
> **Author:** Sandra Senn · **Module:** KIP · **Date:** 06.12.2026
> **Deadline:** SW 12

---

## 1. Einleitung

### Kurze Projektbeschreibung
Unhinged ist eine iOS-Applikation, die Abenteurer dabei unterstützen soll, gemeinsame Aktivitäten und Erlebnisse zu finden. Dabei steht der Schutz der Privatsphäre im Zentrum. Insbesondere Standortdaten sollen so verarbeitet werden, dass keine unnötigen Rückschlüsse auf den genauen Aufenthaltsort einer Person möglich sind.

### Überblick über die entwickelte Lösung
Die Entwicklung erfolgte mit Claude Code. Entstanden ist eine technische Grundlage mit einer iOS-App auf Basis von Swift und SwiftUI sowie einem Backend mit Vapor und PostgreSQL.
Die Architektur umfasst verschiedene Komponenten für Standortverarbeitung, Authentifizierung, Berechtigungen, Inhaltsfilterung und Qualitätssicherung. Das RegionKit verarbeitet Standortdaten mithilfe von Rasterzellen, Koordinatentransformationen und Geohashes. Für die deterministische Ableitung von Werten wird HMAC verwendet. HMAC ist eine kryptografische Konstruktion auf Basis einer Hashfunktion und dient hier der Standortverarbeitung, nicht der Benutzeranmeldung oder Berechtigungsprüfung.
Weitere Komponenten betreffen Sign in with Apple, Sessions, die Prüfung von Gruppenmitgliedschaften und Zugriffsrechten, einen Inhaltsfilter sowie den AgentHarness für automatisierte Tests mit synthetischen Benutzern.

### Ergebnis vs. Ziele — was wurde umgesetzt, was nicht?
Entstanden ist eine umfangreiche technische Grundlage. Zentrale Backend-Komponenten und Sicherheitsmechanismen wurden implementiert oder vorbereitet. Dazu gehören die Standortverarbeitung, Authentifizierung und Autorisierung sowie erste automatisierte Tests und CI-Prüfungen.
Das Ziel einer vollständig integrierten und benutzbaren iOS-Applikation wurde noch nicht erreicht. Die iOS-App ist nicht fertiggestellt. Auch die vollständige Integration, die Evaluation der Datenschutzmechanismen und die abschliessende Sicherheitsprüfung stehen noch aus.
Das Ergebnis ist deshalb als technischer Prototyp und nicht als produktionsreife Applikation einzuordnen.

---

## 2. Anforderungsszenario und dessen Entwicklung — *LE1*

### Initiales Anforderungsszenario (aus dem Exposé)
Die ursprüngliche Idee war, eine Applikation zu entwickeln, die Abenteurer dabei unterstützt, gemeinsame Aktivitäten zu finden und spontane Begegnungen zu ermöglichen. Benutzer sollten Aktivitäten in ihrer Umgebung entdecken, erstellen und gemeinsam daran teilnehmen können.
Ein wichtiger Bestandteil war von Anfang an der Datenschutz. Damit Aktivitäten in der Nähe angezeigt werden können, muss die Applikation Standortdaten verarbeiten. Gleichzeitig sollte verhindert werden, dass daraus der genaue Aufenthaltsort einer Person abgeleitet werden kann.
Ich ging zu Beginn davon aus, dass sich diese Anforderungen mit einem überschaubaren Umfang umsetzen lassen.


### Hat sich das Anwendungsszenario während der Entwicklung verschoben?
Die Produktidee hat sich nicht wesentlich verändert. Mein Verständnis der notwendigen technischen Umsetzung hat sich jedoch erweitert.
Hinter einer scheinbar einfachen Funktion wie «Aktivitäten in der Nähe anzeigen» stecken zahlreiche technische Fragen. Es reicht beispielsweise nicht, Koordinaten einfach zu runden. Auch wiederholte Abfragen oder die Kombination verschiedener Beobachtungen können Rückschlüsse auf den tatsächlichen Standort ermöglichen.
Ähnlich ist es bei der Benutzerverwaltung. Eine erfolgreiche Anmeldung bestätigt die Identität eines Benutzers, berechtigt ihn aber nicht automatisch zum Zugriff auf alle Ressourcen. Das Backend muss zusätzlich prüfen, ob die Person beispielsweise Mitglied einer Gruppe ist oder eine bestimmte Aktivität bearbeiten darf.
Im Verlauf der Entwicklung wurde mir klar, dass neben den sichtbaren Funktionen viele Anforderungen an Datenschutz, Sicherheit und Architektur berücksichtigt werden müssen.

### Finale Einordnung des Projekts
Unhinged ist zum jetzigen Zeitpunkt ein technischer Prototyp. Der Schwerpunkt liegt auf der Architektur und den Grundlagen für eine datenschutzorientierte Anwendung. Die vollständige Benutzeroberfläche und die Integration aller Funktionen stehen noch aus.
Das Projekt umfasst mehrere anspruchsvolle Teilgebiete: Backend- und iOS-Entwicklung, Kryptografie, Datenschutz, Authentifizierung, Autorisierung und automatisierte Qualitätssicherung. Diese Bereiche müssen nicht nur einzeln funktionieren, sondern auch korrekt zusammenspielen.

### Reflexion: War die initiale Einschätzung korrekt?
Nein. Ich dachte, dass die Umsetzung um einiges einfacher wird.
Die grundlegende Funktionalität schien zunächst überschaubar. Während der Entwicklung wurde aber deutlich, wie viel Aufwand insbesondere die Sicherheits- und Datenschutzanforderungen verursachen.
Ich habe unterschätzt, wie viel Grundlagenwissen notwendig ist, um die technischen Entscheidungen beurteilen zu können. Viele der verwendeten Konzepte waren für mich neue Teilgebiete der Informatik. Um die Standortverarbeitung zu verstehen, musste ich mich beispielsweise zuerst mit Koordinatensystemen, Hashfunktionen, HMAC und Differential Privacy beschäftigen.
Die KI hat die Umsetzung beschleunigt, aber nicht automatisch dafür gesorgt, dass ich die Konzepte verstanden habe. Der Aufbau dieses Verständnisses war ein eigener und zeitintensiver Teil der Entwicklung.

---

## 3. Entwicklungsstrategie und KI-Einsatz — *LE2*

### 3.1 Durchgeführtes Vorgehen mit Beispielen
Die Entwicklung erfolgte grösstenteils KI-unterstützt mit Claude Code. Die KI wurde nicht nur zur Codegenerierung eingesetzt, sondern auch für Planung, Recherche, Erklärungen und Fehleranalyse.
Zu Beginn wurden die Anforderungen und die Architektur strukturiert. Architekturentscheidungen, offene Aufgaben und der Entwicklungsstand wurden in Dokumenten wie docs/plan.md, docs/state.md und den ADRs festgehalten. Mit AGENTS.md und weiteren Projektanweisungen wurde der Kontext für Claude Code definiert.
Die Umsetzung erfolgte anschliessend in kleinere Aufgaben aufgeteilt. Ein Beispiel dafür ist das RegionKit. Statt die gesamte Standortverarbeitung in einem Schritt implementieren zu lassen, wurden einzelne Bereiche wie Rasterbildung, Koordinatentransformation und mathematische Verfahren separat behandelt.
Auch Authentifizierung und Autorisierung wurden als unterschiedliche Aufgaben betrachtet. Die Anmeldung über Sign in with Apple und die Verwaltung von Sessions beantworten die Frage, wer ein Benutzer ist. Die Autorisierung prüft, auf welche Ressourcen dieser Benutzer zugreifen darf.
Neben der Implementierung wurde Claude Code verwendet, um neue Konzepte zu erklären, technische Lösungen zu vergleichen und Fehler zu analysieren.

### 3.2 Was hat funktioniert?
Gut funktioniert hat die Umsetzung klar abgegrenzter Aufgaben. Besonders bei Standardcode, wiederkehrenden Strukturen und Tests konnte viel Zeit eingespart werden.
Hilfreich war auch die Dokumentation des Projekts. Architekturentscheidungen und Anforderungen im Repository festzuhalten, gab der KI einen stabileren Kontext und reduzierte widersprüchliche Vorschläge.
Ein grosser Vorteil war die Möglichkeit, mich schnell in neue Themen einzuarbeiten. Claude konnte komplexe Konzepte erklären und die Erklärungen direkt mit der konkreten Implementierung verbinden. Die KI war damit nicht nur ein Codegenerator, sondern auch ein Lern- und Recherchewerkzeug.

### 3.3 Wo musste das Vorgehen angepasst werden?
Mit zunehmender Komplexität wurde klar, dass die Aufgaben genauer beschrieben werden müssen. Ein allgemeiner Auftrag wie «Implementiere eine sichere Standortverschleierung» ist zu ungenau.
Es müssen die gewünschten Eigenschaften, die technischen Annahmen und die Grenzen der Lösung definiert werden. Andernfalls kann zwar Code entstehen, aber es ist nicht sichergestellt, dass dieser das eigentliche Problem löst.
Deshalb wurde das Vorgehen stärker in Planung, Implementierung und Überprüfung aufgeteilt. Zuerst wurden Anforderungen und Architektur geklärt. Danach wurden einzelne Komponenten implementiert und anschliessend überprüft.
Auch die Dokumentation wurde wichtiger. Bei einem grösseren Projekt reicht es nicht, sich auf den bisherigen Chatverlauf zu verlassen. Der relevante Kontext muss im Repository verfügbar sein.

### 3.4 Was hat nicht funktioniert?
Nicht funktioniert hat die Annahme, dass generierter Code automatisch auch verstandener und vertrauenswürdiger Code ist.
Die KI kann in kurzer Zeit viel Code erstellen. Dadurch wächst der Codebestand teilweise schneller, als ich die zugrunde liegenden Konzepte nachvollziehen kann. Es entsteht eine Lücke zwischen dem, was bereits implementiert ist, und dem, was ich selbst beurteilen kann.
Eine technisch plausibel wirkende Lösung ist zudem nicht zwingend korrekt. Das gilt besonders bei sicherheitsrelevanten Themen. Auch wenn Tests erfolgreich sind, können falsche Annahmen oder nicht berücksichtigte Angriffsmöglichkeiten bestehen bleiben.

### 3.5 Umgang mit Modellgrenzen
Die KI kann Konzepte erklären, Vorschläge machen und Code generieren. Sie kann aber auch falsche Annahmen treffen oder Anforderungen unvollständig interpretieren. Die Korrektheit einer Lösung kann sie nicht garantieren.
Deshalb habe ich versucht, die KI nicht als alleinige Entscheidungsinstanz einzusetzen. Bei wichtigen Architekturentscheidungen mussten die Grundlagen recherchiert und verstanden werden. Die Anforderungen wurden möglichst konkret formuliert und die Resultate anschliessend überprüft.
Die wichtigste Erkenntnis ist, dass ein guter Prompt weder Fachwissen noch eine Überprüfung der Lösung ersetzt. Er hilft aber, vorhandenes Wissen gezielter einzusetzen und fehlendes Wissen schneller aufzubauen.

---

## 4. Verständnis und Ownership — *LE3*

### 4.1 Verständnistiefe der verschiedenen Komponenten
Die Einschätzung beschreibt mein eigenes Verständnis zum jetzigen Zeitpunkt. Sie bewertet nicht die technische Korrektheit der Komponenten, sondern wie gut ich die Konzepte und deren Umsetzung selbst erklären und beurteilen kann.

| Komponente | Verständnistiefe | Begründung |
|---|---|---|
| RegionKit — grid, projection, geohash | Grundlagen | Ich verstehe die Rasterung, Koordinatentransformationen und Geohashes. Die vollständige sicherheitstechnische Beurteilung fehlt mir noch. |
| RegionKit — planar Laplace / Lambert W₋₁ | Grundlagen | Die Idee der Standortverschleierung und die Funktion der Verfahren, ist mir bekannt. Die mathematische Herleitung und Parametrisierung kann ich noch nicht vollständig selbst beurteilen. |
| Auth (Sign in with Apple, sessions) | Grundlagen | Ich kenn den Anmeldeablauf und die Rolle von Sessions und Tokens. Für die vollständige Beurteilung der Tokenvalidierung fehlt mir noch Erfahrung |
| Authorization / membership (IDOR) | Grundlagen | Ich verstehe den Unterschied zwischen Authentifizierung und Autorisierung sowie das Risiko von IDOR. Nicht alle möglichen Berechtigungsfehler kann ich selbstständig ausschliessen. |
| HMAC — kryptografische Verwendung im RegionKit | Grundlagen | Ich kenne HMAC als schlüsselabhängige Konstruktion auf Basis einer Hashfunktion und kann es von Passwort-Hashing, Authentifizierung und Autorisierung unterscheiden. |
| ContentFilter (normalisation, matcher) | Idee verstanden | Die Normalisierung und Erkennung problematischer Inhalte kenne ich. Die Grenzen und Erkennungsqualität kann ich noch nicht vollständig beurteilen. |
| Activities / chat / block-report |Idee verstanden | Ich verstehe die funktionalen Zusammenhänge, aber nicht alle Details der Umsetzung und Integration. |
| AgentHarness | kaum | Ich verstehe die Idee synthetischer Benutzer und automatisierter Angriffsszenarien. Die konkrete Umsetzung kann ich kaum selbst beurteilen. |
| iOS app |  kaum | Die grundlegende Struktur von SwiftUI ist mir bekannt. Die praktische Erfahrung mit der vollständigen Anwendung fehlt noch. |
| CI / release guardrails | Grundlagen | Die Grundidee kenn ich aus sko und habe sie versucht so umzusetzten. |

### 4.2 Methoden zur Herstellung von Verständnis
Die Herausforderung ist, dass es sich um sehr spezifische Teilgebiete innerhalb grösserer IT-Fachgebiete handelt, in denen ich bisher wenig Erfahrung hatte.
Bereits das Erarbeiten der Grundlagen hat deshalb viel Zeit in Anspruch genommen. Bevor ich beispielsweise die Standortverschleierung beurteilen konnte, musste ich zuerst Koordinatensysteme, Geohashes und die mathematischen Grundlagen von Differential Privacy verstehen.
Dafür habe ich Erklärvideos und Tutorials verwendet, im Web recherchiert und Claude um Zusammenfassungen und Erklärungen gebeten. Die KI war besonders hilfreich, um komplexe Themen in kleinere Teile aufzubrechen und direkt anhand der Implementierung zu erklären.
Bei sicherheitsrelevanten Themen reicht eine verständliche Erklärung jedoch nicht aus. Die Konzepte müssen mit geeigneten Dokumentationen und weiteren Quellen abgeglichen werden.
Mein Verständnis ist deshalb nicht bei allen Komponenten gleich tief. Bei einigen verstehe ich die Idee und den Zweck, kenne die mathematischen oder sicherheitstechnischen Details nicht umfassend.

### 4.3 Ownership und Verantwortung
Wenn man sich nicht die Zeit nimmt, die Grundlagen zu erarbeiten, versteht man auch das gevibecodete Projekt nicht.
Die KI kann die Umsetzung übernehmen, aber nicht die Verantwortung für das Resultat. Wenn ich Code in ein Projekt übernehme, muss ich grundsätzlich verstehen, was er macht, welche Annahmen dahinterstehen und welche Folgen Fehler haben können.
Gerade bei Unhinged ist das wichtig, weil die Anwendung sensible Standort- und Benutzerdaten verarbeitet. Fehler in der Standortverarbeitung oder Autorisierung können dazu führen, dass persönliche Informationen offengelegt werden.
Ownership bedeutet für mich deshalb nicht nur, den Code erstellt oder generiert zu haben. Es bedeutet, die Architektur und ihre Risiken beurteilen und die Verantwortung dafür übernehmen zu können. Dazu gehört auch, die Grenzen des eigenen Wissens zu kennen.

### 4.4 Kritische Reflexion
Zum jetzigen Zeitpunkt habe ich noch zu wenig Vertrauen in die Applikation, insbesondere in ihre Sicherheit und in mein eigenes Verständnis der sicherheitsrelevanten Komponenten.
Das bedeutet nicht, dass die implementierten Konzepte grundsätzlich falsch sind. Ich kann ihre korrekte Umsetzung und ihre Grenzen aber noch nicht ausreichend selbstständig beurteilen.
Bei einzelnen Komponenten verstehe ich die Idee und kann erklären, weshalb sie benötigt werden. Das reicht jedoch nicht aus, um beispielsweise die Standortverschleierung als sicher einzustufen oder alle Berechtigungsprüfungen zu bestätigen.
Erfolgreiche Tests sind ebenfalls kein vollständiger Sicherheitsnachweis. Sie zeigen, dass definierte Szenarien funktionieren. Sie beweisen nicht, dass alle relevanten Fehler und Angriffsmöglichkeiten abgedeckt sind.
Deshalb ist mir die Unterscheidung zwischen einem technischen Prototyp wie in diesem Fall und einer Applikation wichtig.

### 4.5 Risiken und Sicherheit
Hier fehlen mir vor allem Erfahrung und Expertenwissen. Bei Datenschutz, Kryptografie und Anwendungssicherheit kann ich nicht davon ausgehen, dass mein aktuelles Grundlagenverständnis ausreicht, um alle Risiken zu erkennen.
Bei der Standortverschleierung muss beispielsweise nicht nur die mathematische Implementierung stimmen. Auch die gewählten Parameter und mögliche Angriffe durch wiederholte Abfragen müssen überprüft werden.
Bei der Autorisierung muss sichergestellt sein, dass Benutzer nur auf Ressourcen zugreifen können, für die sie tatsächlich berechtigt sind. Eine korrekte Anmeldung allein reicht dafür nicht aus.
Ein Shipping der Applikation wäre für mich erst dann in Betracht zu ziehen, wenn ein Experte die sicherheitsrelevante Architektur und Implementierung überprüft hat und ich mein eigenes Wissen in diesen Bereichen weiter vertieft habe.

---

## 5. Qualitätssicherung
DDie Qualitätssicherung wurde bereits bei der Planung der Architektur berücksichtigt. Da Unhinged sensible Standort- und Benutzerdaten verarbeitet, reicht es nicht aus, nur die Funktionalität zu testen. Es muss auch geprüft werden, ob Daten geschützt bleiben, Berechtigungen korrekt umgesetzt sind und die Anwendung auf ungewöhnliche oder manipulierte Eingaben angemessen reagiert.
Dafür wurden verschiedene Ebenen vorgesehen: automatisierte Tests, gezielte Angriffsszenarien, statische Prüfungen und CI-Workflows.

### 5.1 Automatisierte Tests
Das Swift-Projekt ist in mehrere Module und Test-Targets aufgeteilt. Dazu gehören UnhingedCoreTests, RegionKitTests, ContentFilterTests, AppTests und AgentHarnessTests.
Die Tests decken unterschiedliche Bereiche ab. Im RegionKit wird die Standortverarbeitung geprüft. Beim ContentFilter werden problematische und unbedenkliche Texte getestet. Die Backend-Tests mit XCTVapor prüfen unter anderem HTTP-Antworten, Authentifizierung, Berechtigungen und die Löschung von Benutzerkonten.
Auch Randfälle werden berücksichtigt. Bei der Autorisierung wird beispielsweise geprüft, ob Benutzer auf fremde Ressourcen zugreifen können. Solche Tests sollen Sicherheitslücken wie IDOR erkennen.
Für die Standortverarbeitung gibt es zudem Metamorphic Tests. Es werden nicht nur einzelne Resultate geprüft, sondern Eigenschaften, die auch bei veränderten Eingaben erhalten bleiben sollen. Dazu gehören beispielsweise stabile Resultate bei gleichem Seed und das Verhalten bei Bewegungen innerhalb derselben Rasterzelle.

### 5.2 Qualitätssicherung der Standortverarbeitung
Der Schutz von Standortdaten ist ein zentraler Bestandteil von Unhinged. Deshalb wird geprüft, ob exakte Benutzerkoordinaten unbeabsichtigt in Datenbank oder API-Antworten gelangen.
Dafür gibt es Tests, die erlaubte Antwortfelder kontrollieren und sicherstellen sollen, dass Koordinatenspalten nur dort vorhanden sind, wo sie benötigt werden. Auch das Logging wird berücksichtigt: Ein Log-Scrubbing-Mechanismus soll verhindern, dass sensible Standortinformationen in Logs erscheinen.
Ein weiterer Bestandteil ist die Begrenzung von Abfragen. Wiederholte Anfragen könnten dazu verwendet werden, den Standort einer Person schrittweise einzugrenzen. Deshalb ist ein Query Budget von 30 Anfragen pro Stunde vorgesehen. Bei Überschreitung soll das Backend mit HTTP 429 ("too many requests") und Retry-After antworten.
Damit wird berücksichtigt, dass nicht nur eine einzelne Standortfreigabe ein Risiko darstellen kann, sondern auch die Kombination vieler Beobachtungen.

### 5.3 AgentHarness und adversariale Tests
Der AgentHarness dient dazu, mit synthetischen Benutzern gegen ein Test-Backend zu arbeiten. Damit sollen realistische Nutzungsszenarien und gezielte Angriffsversuche geprüft werden.
Die vorgesehenen Szenarien umfassen unter anderem das Erstellen und Entdecken von Aktivitäten, Gruppenmitgliedschaften, Blockierungen und Berechtigungsprüfungen.
Zusätzlich gibt es adversariale Szenarien, bei denen versucht wird, die Standortverschleierung zu umgehen. Dazu gehören Trilateration, Boundary Probing, das Mitteln wiederholter Beobachtungen und eine grosse Anzahl gezielter Anfragen.
Die Idee ist, die Standortverarbeitung nicht nur aus Sicht eines normalen Benutzers zu testen, sondern auch aus Sicht einer Person, die möglichst viele Informationen gewinnen möchte.
Die Harness-Komponenten und grundlegenden Tests sind im Projekt vorhanden. Der vollständige automatisierte Durchlauf der Szenarien gegen ein laufendes Backend in der CI ist noch offe

### 5.4 CI, statische Prüfungen und Release Guardrails
Neben den Funktionstests gibt es mehrere automatisierte Prüfungen im GitHub-Repository.
Der Linux-CI-Workflow führt Formatierungsprüfungen, Builds und Tests mit einer PostGIS-Datenbank aus. Zusätzlich wird geprüft, dass testbezogener Code nicht versehentlich in einem Release-Build enthalten ist.
Der iOS-CI-Workflow verwendet XcodeGen und führt Tests auf einem macOS-Runner mit verschiedenen iPhone-Simulatorgrössen aus.
Gitleaks prüft das Repository auf versehentlich eingecheckte Secrets. Dependabot erstellt Vorschläge zur Aktualisierung von Swift-Paketen und GitHub-Actions.
Zusätzlich sind Testfunktionen wie Test-Authentifizierung und Testdaten durch #if TESTING auf Debug-Builds beschränkt. Ein Release-Check sucht im Release-Binary nach entsprechenden Markern. Damit soll verhindert werden, dass Testfunktionen versehentlich in einer produktiven Version verfügbar sind.


### 5.5 Grenzen der bisherigen Qualitätssicherung
Die Qualitätssicherung ist noch nicht abgeschlossen. Insbesondere der vollständige CI-Durchlauf des AgentHarness und die abschliessende Evaluation der Standortverarbeitung stehen noch aus. Auch die Dokumentation, mit der ich sicherheitskritische Implementierungen selbst erklären und nachvollziehen kann, ist noch nicht vollständig.
Automatisierte Tests decken zudem nur die Szenarien ab, die tatsächlich definiert wurden. Auch viele bestandene Tests beweisen deshalb nicht, dass keine Sicherheitslücken vorhanden sind.
Die vorhandene Test- und CI-Infrastruktur ist eine wichtige Grundlage. Sie ersetzt aber weder mein eigenes Verständnis noch eine unabhängige Sicherheitsprüfung. Zum jetzigen Zeitpunkt reicht sie deshalb nicht aus, um die Applikation als produktionsreif einzustufen.

---

## 6. Fazit und Lessons Learned
Ein Chatbot öffnet die Tür zu neuen Teilgebieten der IT, in denen man selbst noch kein Experte ist. Man kann gute Prototypen bauen und Standardcode schneller erstellen. Dadurch bleibt mehr Zeit für die meiner Meinung nach spannenderen Teile eines Projekts: Analyse, Design und grundlegende Architekturentscheidungen.
Das war für mich eine der grössten Chancen beim Einsatz von KI. Ich konnte mich mit Themen beschäftigen, die ich ohne diese Unterstützung vermutlich nicht in dieser Breite angegangen wäre. Die KI hat mir geholfen, neue Konzepte zu verstehen, technische Möglichkeiten zu untersuchen und eine umfangreiche technische Grundlage aufzubauen.
Gleichzeitig wurde deutlich, dass die Geschwindigkeit der Codegenerierung nicht der Geschwindigkeit des eigenen Lernprozesses entspricht. Der Code kann schneller wachsen, als man die dahinterliegenden Konzepte versteht. Gerade bei sicherheitsrelevanten Themen entsteht dadurch eine Lücke zwischen dem vorhandenen Code und dem eigenen Verständnis.
Die wichtigste Erkenntnis ist für mich, dass die Vorteile von KI-gestützter Entwicklung nur dann einen Wert haben, wenn man die Kontrolle über das Resultat behält. Es bringt wenig, eine umfangreiche Applikation zu bauen, wenn man nicht versteht, wie sie funktioniert, wo ihre Grenzen liegen und welche Risiken bestehen.
Vibe Coding bedeutet für mich deshalb nicht, möglichst viel Code möglichst schnell generieren zu lassen. Der Mehrwert entsteht, wenn die KI die eigene Arbeit unterstützt und beschleunigt, während die Verantwortung für Analyse, Architektur und Qualität beim Menschen bleibt.
Unhinged hat mir gezeigt, wie viel mit KI-Unterstützung möglich ist. Gleichzeitig habe ich unterschätzt, wie komplex die Umsetzung werden würde. Das Projekt ist für mich erst dann wirklich abgeschlossen, wenn ich nicht nur sagen kann, dass der Code funktioniert, sondern auch verstehe, weshalb er funktioniert und ob ich die Verantwortung dafür übernehmen kann.

---

## Anhänge (optional, nicht im Seitenumfang)
