' AMÉUX : écran du salon étudiant sur la TV Roku, en économiseur d'écran
' (Paramètres → Thème → Économiseurs d'écran → AMÉUX). N'importe quelle touche le ferme (Roku s'en charge).
' Première fois : la TV affiche un code, à entrer dans AMÉUX Flux (Annonces → Écran du salon → Connecter un écran).

sub RunScreenSaver()
    ecran = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    ecran.SetMessagePort(port)
    ecran.CreateScene("Economiseur")
    ecran.Show()
    while true
        msg = wait(0, port)
        if type(msg) = "roSGScreenEvent" and msg.IsScreenClosed() then return
    end while
end sub
