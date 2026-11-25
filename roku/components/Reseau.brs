' action « jumeler » (valeur = code), « liste », « police » (valeur = adresse du fichier), « oublier ».
' Le jeton reçu au jumelage est gardé dans la mémoire de la TV (section « ameux »), jamais affiché.

sub init()
    m.top.functionName = "executer"
end sub

sub executer()
    action = m.top.action
    if action = "jumeler"
        m.top.resultat = jumeler(m.top.valeur)
    else if action = "liste"
        m.top.resultat = liste()
    else if action = "police"
        m.top.resultat = police(m.top.valeur)
    else if action = "cache"
        m.top.resultat = garderImages(ParseJson(m.top.valeur))
    else if action = "lireEtat"
        m.top.resultat = lireEtat()
    else if action = "oublier"
        reg = CreateObject("roRegistrySection", "ameux")
        reg.Delete("jeton")
        reg.Flush()
        CreateObject("roFileSystem").Delete(FICHIER_JETON())
        m.top.resultat = { ok: true }
    end if
end sub

' Le jeton est gardé à deux endroits : la mémoire de la chaîne, et le dossier tmp: que Roku partage
' avec l'économiseur d'écran (sa mémoire n'est pas toujours la même que celle de la chaîne).
function FICHIER_JETON() as String
    return "tmp:/ameux-jeton.txt"
end function

function lireJeton() as String
    reg = CreateObject("roRegistrySection", "ameux")
    if reg.Exists("jeton") and reg.Read("jeton") <> "" then return reg.Read("jeton")
    if CreateObject("roFileSystem").Exists(FICHIER_JETON()) then return ReadAsciiFile(FICHIER_JETON()).Trim()
    return ""
end function

sub garderJeton(jeton as String)
    reg = CreateObject("roRegistrySection", "ameux")
    reg.Write("jeton", jeton)
    reg.Flush()
    WriteAsciiFile(FICHIER_JETON(), jeton)
end sub

function nouvelleRequete(adresse as String) as Object
    u = CreateObject("roUrlTransfer")
    u.SetUrl(adresse)
    u.SetCertificatesFile("common:/certs/ca-bundle.crt")
    u.InitClientCertificates()
    u.EnableEncodings(true)
    u.RetainBodyOnError(true)
    port = CreateObject("roMessagePort")
    u.SetMessagePort(port)
    return { u: u, port: port }
end function

' Attend la réponse (20 s au plus). code 0 = pas de réponse.
function attendre(r as Object, lancee as Boolean) as Object
    if not lancee then return { code: 0, corps: "" }
    msg = wait(20000, r.port)
    if type(msg) = "roUrlEvent" then return { code: msg.GetResponseCode(), corps: msg.GetString() }
    r.u.AsyncCancel()
    return { code: 0, corps: "" }
end function

function lireJson(texte as String) as Dynamic
    if texte = invalid or Len(texte) = 0 then return invalid
    return ParseJson(texte)
end function

function jumeler(code as String) as Object
    r = nouvelleRequete(FLUX_URL() + "/api/affichage/jumeler")
    r.u.AddHeader("Content-Type", "application/json")
    rep = attendre(r, r.u.AsyncPostFromString(FormatJson({ code: code })))
    data = lireJson(rep.corps)
    if rep.code = 200 and data <> invalid and data.jeton <> invalid
        garderJeton(data.jeton)
        return { ok: true }
    end if
    if data <> invalid and data.error <> invalid then return { ok: false, erreur: data.error }
    return { ok: false, erreur: "AMÉUX Flux ne répond pas. Vérifie la connexion Internet de la TV." }
end function

function liste() as Object
    jeton = lireJeton()
    if jeton = "" then return { ok: false, nonJumele: true }
    ' Chaîne : recopie le jeton dans tmp: (vidé au redémarrage de la TV) pour l'économiseur.
    ' Économiseur : s'il l'a trouvé dans tmp:, il le garde dans sa propre mémoire, qui ne s'efface pas :
    ' il suffit d'ouvrir la chaîne une fois après l'installation, plus jamais ensuite.
    reg = CreateObject("roRegistrySection", "ameux")
    if reg.Exists("jeton")
        WriteAsciiFile(FICHIER_JETON(), jeton)
    else
        reg.Write("jeton", jeton)
        reg.Flush()
    end if
    r = nouvelleRequete(FLUX_URL() + "/api/roku")
    r.u.AddHeader("Authorization", "Bearer " + jeton)
    rep = attendre(r, r.u.AsyncGetToString())
    print "[ameux] réponse d'AMÉUX Flux : "; rep.code
    if rep.code = 401 then return { ok: false, nonJumele: true }
    data = lireJson(rep.corps)
    if rep.code = 200 and data <> invalid then return { ok: true, liste: data }
    return { ok: false, code: rep.code }
end function

' Police Satoshi (Fontshare) copiée dans la mémoire temporaire de la TV, pour l'heure et les bandeaux.
function police(adresse as String) as Object
    fichier = "tmp:/satoshi-noir.ttf"
    if CreateObject("roFileSystem").Exists(fichier) then return { ok: true, fichier: fichier }
    r = nouvelleRequete(adresse)
    rep = attendre(r, r.u.AsyncGetToFile(fichier))
    if rep.code = 200 then return { ok: true, fichier: fichier }
    return { ok: false }
end function

' ---------- Copies locales (cachefs:) : l'écran continue de tourner pendant une coupure d'Internet ----------

function DOSSIER_CACHE() as String
    return "cachefs:/ameux"
end function

function empreinte(texte as String) as String
    octets = CreateObject("roByteArray")
    octets.FromAsciiString(texte)
    md5 = CreateObject("roEVPDigest")
    md5.Setup("md5")
    return md5.Process(octets)
end function

' demande = { images: [{ cle, url }], garder: [chemins], etat: texte } → { ok, fichiers: { cle: chemin } }
' Télécharge les images pas encore copiées, garde la liste (etat.json), efface les copies qui ne servent plus.
function garderImages(demande as Dynamic) as Object
    if demande = invalid then return { ok: false }
    fs = CreateObject("roFileSystem")
    if not fs.Exists(DOSSIER_CACHE()) then fs.CreateDirectory(DOSSIER_CACHE())
    fichiers = {}
    utiles = {}
    for each chemin in demande.garder
        utiles[chemin] = true
    end for
    for each image in demande.images
        if image.url <> invalid and image.url <> ""
            chemin = DOSSIER_CACHE() + "/" + empreinte(image.url) + ".img"
            if not fs.Exists(chemin)
                r = nouvelleRequete(image.url)
                rep = attendre(r, r.u.AsyncGetToFile(chemin + ".part"))
                if rep.code = 200 then fs.Rename(chemin + ".part", chemin) else fs.Delete(chemin + ".part")
            end if
            if fs.Exists(chemin)
                fichiers[image.cle] = chemin
                utiles[chemin] = true
            end if
        end if
    end for
    if demande.etat <> invalid then WriteAsciiFile(DOSSIER_CACHE() + "/etat.json", demande.etat)
    for each nom in fs.GetDirectoryListing(DOSSIER_CACHE())
        chemin = DOSSIER_CACHE() + "/" + nom
        if nom <> "etat.json" and utiles[chemin] = invalid then fs.Delete(chemin)
    end for
    return { ok: true, fichiers: fichiers }
end function

' Dernière liste gardée (après un redémarrage sans Internet).
function lireEtat() as Object
    chemin = DOSSIER_CACHE() + "/etat.json"
    if not CreateObject("roFileSystem").Exists(chemin) then return { ok: false }
    etat = ParseJson(ReadAsciiFile(chemin))
    if etat = invalid then return { ok: false }
    return { ok: true, etat: etat }
end function
