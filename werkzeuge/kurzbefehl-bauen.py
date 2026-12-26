# Schreibt den Kurzbefehl „DisplayQuad“ (unsigniert) nach build/kurzbefehl/DisplayQuad-unsigniert.shortcut neben werkzeuge/.
#   python3 kurzbefehl-bauen.py [Zieldatei]
# Danach von Hand signieren:
#   shortcuts sign --mode anyone --input build/kurzbefehl/DisplayQuad-unsigniert.shortcut --output Ressourcen/DisplayQuad.shortcut
# NIE --mode people-who-know-me: Diese Signatur enthält Kontodaten des Unterzeichners.
#
# Eingabe beim Lauf: JSON {"<x>_<y>_<b>_<h>": {"x":…,"y":…,"w":…,"h":…}} oder mit "<x>_<y>_<b>_<h>_<Titel>" als Schlüssel; w und h fehlen,
# wenn die Größe bleibt (Gegenstück: Sources/TeilerKit/Kurzbefehleingabe.swift). Je Fenster zuerst der Schlüssel aus der Lage; nur wenn dort
# nichts steht, der mit Titel. Ohne Eintrag bleibt das Fenster stehen.
import pathlib, plistlib, sys, uuid

U = lambda: str(uuid.uuid4()).upper()
AUSGABE = 'WFTextTokenAttachment'


def ausgabe(kennung, name):
    return {'Value': {'OutputUUID': kennung, 'Type': 'ActionOutput', 'OutputName': name}, 'WFSerializationType': AUSGABE}


def roh(kennung, name):
    return {'OutputUUID': kennung, 'Type': 'ActionOutput', 'OutputName': name}


def eigenschaft(name):
    return {'VariableName': 'Repeat Item', 'Type': 'Variable',
            'Aggrandizements': [{'Type': 'WFPropertyVariableAggrandizement', 'PropertyName': name}]}


def text(teile):
    """Fester Text und eingesetzte Werte gemischt; jeder Wert steht als ein Platzhalterzeichen im Text."""
    s, stellen = '', {}
    for t in teile:
        if isinstance(t, str):
            s += t
        else:
            stellen['{%d, 1}' % len(s)] = t
            s += '\ufffc'
    return {'Value': {'string': s, 'attachmentsByRange': stellen}, 'WFSerializationType': 'WFTextTokenString'}


def a(name, **p):
    return {'WFWorkflowActionIdentifier': 'is.workflow.actions.' + name, 'WFWorkflowActionParameters': p}


ELEMENT = {'Value': {'VariableName': 'Repeat Item', 'Type': 'Variable'}, 'WFSerializationType': AUSGABE}
LAGE = [eigenschaft('X Position'), '_', eigenschaft('Y Position'), '_', eigenschaft('Width'), '_', eigenschaft('Height')]


def nachschlagen(woerterbuch, schluessel, kennung):
    return a('getvalueforkey', UUID=kennung, WFGetDictionaryValueType='Value', WFDictionaryKey=schluessel,
             WFInput=ausgabe(woerterbuch, 'Dictionary'))


def wenn_da(gruppe, eintrag):   # 100 = „hat einen beliebigen Wert“
    return a('conditional', GroupingIdentifier=gruppe, WFControlFlowMode=0, WFCondition=100,
             WFInput={'Type': 'Variable', 'Variable': ausgabe(eintrag, 'Dictionary Value')})


def stellen(eintrag):
    """Bewegen; hat der Eintrag eine Breite: Größe setzen und noch einmal bewegen, sonst begrenzt der alte Bildschirm die Größe."""
    w = {k: U() for k in 'xywh'}
    gruppe = U()
    wert = lambda k: a('getvalueforkey', UUID=w[k], WFGetDictionaryValueType='Value', WFDictionaryKey=k,
                       WFInput=ausgabe(eintrag, 'Dictionary Value'))
    v = lambda k: ausgabe(w[k], 'Dictionary Value')
    bewegen = a('movewindow', WFWindow=ELEMENT, WFPosition='Coordinates', WFXCoordinate=v('x'), WFYCoordinate=v('y'),
                WFBringToFront=False)
    groesse = a('resizewindow', WFWindow=ELEMENT, WFConfiguration='Dimensions', WFWidth=v('w'), WFHeight=v('h'),
                WFBringToFront=False)
    return [wert('x'), wert('y'), bewegen, wert('w'), wenn_da(gruppe, w['w']), wert('h'), groesse, bewegen,
            a('conditional', GroupingIdentifier=gruppe, WFControlFlowMode=2, UUID=U())]


wb, fe, schleife, w1, w2, t1, t2, t2ohne, e1, e2 = [U() for _ in range(10)]
schritte = [
    a('detect.dictionary', UUID=wb, WFInput={'Value': {'Type': 'ExtensionInput'}, 'WFSerializationType': AUSGABE}),
    a('filter.windows', UUID=fe),
    a('repeat.each', GroupingIdentifier=schleife, WFControlFlowMode=0, WFInput=ausgabe(fe, 'Windows')),
    a('gettext', UUID=t1, WFTextActionText=text(LAGE)),
    nachschlagen(wb, text([roh(t1, 'Text')]), e1),
    wenn_da(w1, e1),
    *stellen(e1),
    a('conditional', GroupingIdentifier=w1, WFControlFlowMode=1),   # „Sonst“: ein eben bewegtes Fenster wird nie erneut getroffen
    # Das Fenster selbst als Text ist genau sein Titel; eine eigene Eigenschaft „Titel“ haben Fenster in Kurzbefehle nicht.
    a('gettext', UUID=t2, WFTextActionText=text([roh(t1, 'Text'), '_', {'VariableName': 'Repeat Item', 'Type': 'Variable'}])),
    # Kurzbefehle liest einen Punkt im Schlüssel als Pfad.
    a('text.replace', UUID=t2ohne, WFReplaceTextFind='.', WFReplaceTextReplace=' ', WFReplaceTextRegularExpression=False,
      WFInput=text([roh(t2, 'Text')])),
    nachschlagen(wb, text([roh(t2ohne, 'Updated Text')]), e2),
    wenn_da(w2, e2),
    *stellen(e2),
    a('conditional', GroupingIdentifier=w2, WFControlFlowMode=2, UUID=U()),
    a('conditional', GroupingIdentifier=w1, WFControlFlowMode=2, UUID=U()),
    a('repeat.each', GroupingIdentifier=schleife, WFControlFlowMode=2, UUID=U()),
    a('nothing'),   # kein Ergebnis zurückgeben, sonst fragt macOS nach der Ausgabe
]
ziel = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parent.parent / 'build/kurzbefehl/DisplayQuad-unsigniert.shortcut'
ziel.parent.mkdir(parents=True, exist_ok=True)
with open(ziel, 'wb') as f:
    plistlib.dump({
        'WFWorkflowMinimumClientVersion': 900, 'WFWorkflowMinimumClientVersionString': '900', 'WFWorkflowClientVersion': '2607.1.3',
        'WFWorkflowIcon': {'WFWorkflowIconStartColor': 463140863, 'WFWorkflowIconGlyphNumber': 59511},
        'WFWorkflowTypes': [], 'WFWorkflowInputContentItemClasses': ['WFStringContentItem', 'WFGenericFileContentItem'],
        'WFWorkflowOutputContentItemClasses': [], 'WFQuickActionSurfaces': [], 'WFWorkflowImportQuestions': [],
        'WFWorkflowHasShortcutInputVariables': True, 'WFWorkflowHasOutputFallback': False, 'WFWorkflowActions': schritte,
    }, f, fmt=plistlib.FMT_BINARY)
print(len(schritte), 'Schritte →', ziel)
