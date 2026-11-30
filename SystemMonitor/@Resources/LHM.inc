; Fetches LibreHardwareMonitor's whole sensor tree. Skins pick values out of it with
; child WebParser measures: URL=[MeasureLHM], StringIndex=1, RegExp=#SensorRegExp#<id>"

[MeasureLHM]
Measure=WebParser
URL=http://localhost:#Port#/data.json
UpdateRate=#SensorUpdateRate#
ForceReload=1
CodePage=65001
RegExp=(?s)^(.*)$
FinishAction=[!SetVariable LHMOk 1]
OnConnectErrorAction=[!SetVariable LHMOk 0]
OnRegExpErrorAction=[!SetVariable LHMOk 0]

; Seconds LibreHardwareMonitor has been unreachable. After a few, the card says so
; (meters MeterLHMHintBox / MeterLHMHint, group LHMHint, at the end of each skin)
; instead of just showing "--" everywhere.
[MeasureLHMDown]
Measure=Calc
Formula=(#LHMOk# = 0) ? Min(MeasureLHMDown + 1, 100) : 0
DynamicVariables=1
IfCondition=MeasureLHMDown >= 6
IfTrueAction=[!ShowMeterGroup LHMHint][!Redraw]
IfFalseAction=[!HideMeterGroup LHMHint][!Redraw]

[StyleLHMHintBox]
Shape=Rectangle 0.5,0.5,227,(#LHMHintH#-1),8 | Fill Color #ColorBg# | StrokeWidth 1 | Stroke Color #ColorWarm#
Shape2=Rectangle 0.5,0.5,227,(#LHMHintH#-1),8 | Fill Color #ColorBg# | StrokeWidth 0
X=16
Group=LHMHint
Hidden=1

[StyleLHMHint]
FontFace=#FontFace#
FontColor=#ColorText#
FontSize=9
AntiAlias=1
StringAlign=CenterCenter
ClipString=2
W=210
X=130
Group=LHMHint
Hidden=1
Text=LibreHardwareMonitor isn't running.#CRLF#Start it to see temperatures here.
ToolTipText=These readings come from LibreHardwareMonitor's Remote Web Server (port #Port#). Start LibreHardwareMonitor and turn on Options > Remote Web Server.
