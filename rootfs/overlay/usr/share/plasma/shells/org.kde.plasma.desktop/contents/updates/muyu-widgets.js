// runs once per user: put the tablet's own widgets and the system switch on the panel
var p = panels();
for (var i = 0; i < p.length; i++) {
    var t = p[i].widgets("org.kde.plasma.icontasks");
    if (t.length > 0) {
        t[0].currentConfigGroup = ["General"];
        t[0].writeConfig("launchers", "applications:systemsettings.desktop,applications:org.kde.konsole.desktop,preferred://filemanager,preferred://browser,applications:muyu-to-hyperos.desktop");
        ["org.muyu.powermode", "org.muyu.pencharger"].forEach(function (id) { p[i].addWidget(id); });
        break;
    }
}
