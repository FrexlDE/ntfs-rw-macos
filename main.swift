// NTFS-RW · macOS 12+ · lokal kompilierbare AppKit-App mit WebKit-Oberfläche.
// Assets.cli und Assets.ui werden beim Bauen aus den mitgelieferten Quellen
// eingebettet. Keine nachladbaren Webseiten, keine Shellbefehle aus der UI.
import AppKit
import WebKit
import Darwin

// App-owned labels use this preference. Never translate a device path,
// the CLI protocol or an argument used for a privileged operation.
enum UILanguage {
    static let key="NTFSRW.language"
    static var choice:String { UserDefaults.standard.string(forKey:key) ?? "system" }
    static var english:Bool {
        switch choice {
        case "de": return false
        case "en": return true
        default: return Locale.preferredLanguages.first?.lowercased().split(separator:"-").first != "de"
        }
    }
}
private func tr(_ de:String,_ en:String)->String { UILanguage.english ? en : de }

struct Drive {
    let node: String, uuid: String, label: String, state: String, path: String
    let location: String, bytes: String, partition: String, writable: Bool, owner: String
    var snapshot: String { [String(node.dropFirst(5)), uuid, partition, bytes, state].joined(separator: "|") }
    var json: [String: Any] {
        ["node":node, "uuid":uuid, "name": label == "-" ? tr("Ohne Namen", "Untitled") : label,
         "state":state, "path":path, "location":location, "bytes":bytes,
         "writable":writable, "owner":owner, "key":snapshot]
    }
    init?(_ line: String) {
        let c = line.components(separatedBy: "\t")
        guard c.count == 10, c[0].range(of: #"^/dev/disk[0-9]+(s[0-9]+)?$"#, options:.regularExpression) != nil,
              [c[1],c[7]].allSatisfy({ $0 == "-" || $0.range(of: #"^[0-9A-Fa-f-]{8,64}$"#, options:.regularExpression) != nil }),
              let size = UInt64(c[6]), size > 0,
              ["native-ro","native-stale","offline","owned-rw","owned-ro","stale","foreign-rw","foreign-ro","conflict"].contains(c[3])
        else { return nil }
        node=c[0]; uuid=c[1]; label=c[2]; state=c[3]; path=c[4]
        location=c[5]; bytes=c[6]; partition=c[7]; writable=c[8]=="true"; owner=c[9]
    }
    func permits(_ action:String) -> Bool {
        guard location == "extern" else { return false }
        switch action {
        case "mount","preview": return writable && ["offline","native-ro","native-stale"].contains(state)
        case "access": return ["native-ro","native-stale","offline"].contains(state)
        case "importFiles": return uuid != "-" && permits("mount")
        case "probe": return state == "offline"
        case "test","transfer": return state == "owned-rw"
        case "unmount": return ["native-ro","native-stale","owned-rw","owned-ro","stale"].contains(state)
        case "eject": return state == "offline" || permits("unmount")
        default: return false
        }
    }
}

// Die App speichert ausschließlich Komponenten unterhalb des aktuellen
// Mountpunkts. Bei jeder Auswahl den Pfad ohne Folgen von Symlinks öffnen.
final class CopyFolder {
    let fd:Int32
    let path:String
    let relative:String
    let identity:stat
    static func key(_ d:Drive)->String { "target." + d.uuid.lowercased() }
    static func preferred(_ d:Drive)->String {
        guard d.uuid != "-", let rel=UserDefaults.standard.string(forKey:key(d)), !rel.isEmpty else { return d.path }
        return d.path+"/"+rel
    }
    func remember(_ d:Drive) {
        if d.uuid != "-" { UserDefaults.standard.set(relative,forKey:Self.key(d)) }
    }
    init?(_ d:Drive,_ selected:String, report:(String)->Void = { _ in }) {
        var selection=selected
        while selection.count>1 && selection.hasSuffix("/") { selection.removeLast() }
        guard d.permits("transfer"), d.path.hasPrefix("/Volumes/NTFS-"),
              !d.path.dropFirst("/Volumes/".count).contains("/"),
              selection==d.path || selection.hasPrefix(d.path+"/"),
              selection.rangeOfCharacter(from:.controlCharacters)==nil else {
            report(tr("Auswahl außerhalb der aktiven Sitzung oder kein Schreibmount.", "The selection is outside the current session or the volume is not mounted for writing."))
            return nil
        }
        let rel=selection==d.path ? "" : String(selection.dropFirst(d.path.count+1))
        let flags=O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_RDONLY
        // Wie im CLI-Schreibtest das lokale /Volumes unabhängig von der
        // Netzwerkansicht prüfen. Kein Lookup von ".." über FUSE-T.
        var root=stat(), current=stat(), parent=stat()
        guard fstatat(AT_FDCWD,"/Volumes",&parent,AT_SYMLINK_NOFOLLOW)==0,
              (parent.st_mode & mode_t(S_IFMT))==mode_t(S_IFDIR) else {
            report(tr("Lokales Verzeichnis /Volumes nicht prüfbar · errno \(errno)", "Cannot verify the local /Volumes directory · errno \(errno)"))
            return nil
        }
        var here=Darwin.open(d.path,flags)
        guard here>=0 else { report(tr("Volume lässt sich nicht öffnen · errno \(errno)", "Cannot open the volume · errno \(errno)")); return nil }
        guard fstat(here,&root)==0 else {
            report(tr("Volume nicht prüfbar · errno \(errno)", "Cannot verify the volume · errno \(errno)")); Darwin.close(here); return nil
        }
        guard parent.st_dev != root.st_dev else {
            report(tr("Am Ziel ist kein eigenes Dateisystem eingebunden.", "No separate file system is mounted here.")); Darwin.close(here); return nil
        }
        current=root
        if !rel.isEmpty {
            for part in rel.components(separatedBy:"/") {
                guard !part.isEmpty, part != ".", part != ".." else { Darwin.close(here); return nil }
                let next=Darwin.openat(here,part,flags,0)
                Darwin.close(here)
                guard next>=0 else { report(tr("Unterordner nicht zugänglich · errno \(errno)", "Cannot access subfolder · errno \(errno)")); return nil }
                here=next
                guard fstat(here,&current)==0, current.st_dev==root.st_dev else { Darwin.close(here); return nil }
            }
        }
        fd=here; identity=current; path=selection; relative=rel
    }
    deinit { Darwin.close(fd) }
    func same(_ other:CopyFolder)->Bool {
        identity.st_dev==other.identity.st_dev && identity.st_ino==other.identity.st_ino
    }
    func free(_ name:String)->Bool {
        var s=stat()
        return !name.isEmpty && name != "." && name != ".." && !name.contains("/") &&
            fstatat(fd,name,&s,AT_SYMLINK_NOFOLLOW) != 0 && errno==ENOENT
    }
    // Nur bereits byteweise verglichene Dateien auf demselben Volume.
    // Nie ein normales rename mit Überschreibverhalten verwenden.
    func publish(_ name:String,from stage:CopyFolder)->String? {
        var s=stat()
        guard free(name), fstatat(stage.fd,name,&s,AT_SYMLINK_NOFOLLOW)==0,
              s.st_dev==identity.st_dev, (s.st_mode & mode_t(S_IFMT))==mode_t(S_IFREG)
        else { return tr("Name belegt oder Datei geändert · ", "Name taken or file changed · ")+name }
        func matches(_ dir:Int32)->Bool {
            var v=stat()
            return fstatat(dir,name,&v,AT_SYMLINK_NOFOLLOW)==0 &&
                v.st_dev==s.st_dev && v.st_ino==s.st_ino && v.st_size==s.st_size
        }
        if renameatx_np(stage.fd,name,fd,name,UInt32(RENAME_EXCL)) != 0 {
            let code=errno
            guard [ENOTSUP,EINVAL,ENOSYS,EOPNOTSUPP,EPERM].contains(code),
                  matches(stage.fd), free(name) else { return tr("Verschieben fehlgeschlagen · \(name) · errno \(code)", "Move failed · \(name) · errno \(code)") }
            // Manche Netzwerkvolumes unterstützen kein exklusives Umbenennen.
            guard linkat(stage.fd,name,fd,name,0)==0 else {
                return tr("Sicheres Ablegen fehlgeschlagen · \(name) · rename \(code), link \(errno)", "Safe placement failed · \(name) · rename \(code), link \(errno)")
            }
            guard matches(fd), matches(stage.fd), unlinkat(stage.fd,name,0)==0 else {
                return tr("Beide Pfade prüfen · ", "Check both paths · ")+name
            }
        }
        return matches(fd) ? nil : tr("Zieldatei nicht sicher bestätigt · ", "Could not verify the destination file · ")+name
    }
}

struct ResultText {
    let code: Int, text: String
    func event(_ action:String) -> [String:Any] {
        ["kind":action,"code":code,"text":String(text.suffix(16000))]
    }
}

// Systemdialog statt Passwortfeld. Aktionen und Argumente kommen aus der
// validierten Liste. Die Code-Konstante wird direkt übergeben, ohne dass
// ein mit Benutzerrechten austauschbares Skript als root geöffnet wird.
enum Engine {
    static let authorization = """
    on run argv
        set commandText to "/usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME=/var/root /bin/bash -p -c " & (quoted form of (item 1 of argv)) & " ntfs-rw"
        repeat with j from 2 to (count of argv)
            set commandText to commandText & " " & (quoted form of (item j of argv))
        end repeat
        try
            set outputText to do shell script (commandText & " 2>&1") with administrator privileges
            return "0" & linefeed & outputText
        on error errText number errNumber
            if errNumber is -128 then set errText to "Freigabe abgebrochen."
            return (errNumber as text) & linefeed & errText
        end try
    end run
    """

    static func execute(_ args:[String], admin:Bool = false, progress:((String)->Void)? = nil) -> ResultText {
        let process = Process(), pipe = Pipe()
        process.currentDirectoryURL = URL(fileURLWithPath:"/")
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        // Kein -c mit vom Frontend geliefertem Programmtext.
        if admin {
            process.executableURL = URL(fileURLWithPath:"/usr/bin/osascript")
            process.arguments = ["-e", authorization, Assets.cli] + args + ["--gui-uid", String(getuid())]
        } else {
            process.executableURL = URL(fileURLWithPath:"/bin/bash")
            process.arguments = ["-p","-c",Assets.cli,"ntfs-rw"] + args
        }
        do { try process.run() }
        catch { return ResultText(code: 1, text:error.localizedDescription) }
        // stdout und stderr gemeinsam leeren, damit auch lange Kopien
        // keinen vollen Pipe-Puffer erzeugen. Nur Dateizähler weitergeben.
        var data=Data(), tail=Data()
        let stream=pipe.fileHandleForReading
        while true {
            let chunk=stream.availableData
            if chunk.isEmpty { break }
            data.append(chunk)
            if let notify=progress {
                tail.append(chunk)
                while let newline=tail.firstIndex(of:10) {
                    let line=String(decoding:tail[..<newline],as:UTF8.self)
                    tail.removeSubrange(tail.startIndex...newline)
                    if let part=line.range(of:#"Kopie · (Prüfe )?Datei [0-9]+ von [0-9]+$"#,options:.regularExpression) {
                        let status=String(line[part].dropFirst(8))
                        let english=status.replacingOccurrences(of:"Prüfe Datei",with:"Checking file")
                            .replacingOccurrences(of:"Datei",with:"Copying file")
                            .replacingOccurrences(of:" von ",with:" of ")
                        notify(tr(status.hasPrefix("Prüfe") ? status : "Kopiere "+status,english)+" …")
                    }
                }
            }
        }
        process.waitUntilExit()
        let raw = String(decoding:data, as:UTF8.self).replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
        if admin && process.terminationStatus == 0 {
            let parts = raw.split(separator:"\n",maxSplits:1,omittingEmptySubsequences:false)
            guard parts.count==2, let status=Int(parts[0]) else {
                return ResultText(code:1,text:tr("Rückmeldung unklar. Laufwerk angeschlossen lassen und Status prüfen.", "Unexpected response. Keep the drive connected and check its status."))
            }
            return ResultText(code:status,text:String(parts[1]).trimmingCharacters(in:.newlines))
        }
        return ResultText(code:Int(process.terminationStatus), text:raw.trimmingCharacters(in:.newlines))
    }
    static func scan() -> ([Drive],String) {
        let result=execute(["list","--gui-list"])
        guard result.code == 0 else { return ([],result.text) }
        var found = [Drive](), issues = [String]()
        for line in result.text.components(separatedBy:"\n") where !line.isEmpty {
            if let drive=Drive(line) { found.append(drive) }
            else { issues.append(line) }
        }
        return (found,issues.joined(separator:"\n"))
    }
}

// Jeder Schreibauftrag beginnt mit einer bewussten Auswahl in AppKit.
// Die Liste der Quelldateien bleibt im unprivilegierten Prozess.
struct Job {
    let action:String
    let drive:Drive
    let backend:String
    let files:[String]
    let finderCompat:Bool
    // Nur im nativen Bestätigungsdialog für einen neuen FUSE-T-Mount.
    // Es gibt weder frei eingegebene Optionen noch eine globale Einstellung.
    var mountOptions:[String] {
        if action=="mount" && backend=="fuse-t" && finderCompat { return ["--finder-compat"] }
        return []
    }

    var needsMount:Bool { action == "mount" || action == "importFiles" }
    var needsCopy:Bool { action == "transfer" || action == "importFiles" }
    var eventName:String { needsCopy ? "transfer" : action }
}

extension Drive {
    var displayName:String { label == "-" ? tr("NTFS-Volume", "NTFS volume") : label }
    var mountedByApp:Bool { state == "owned-rw" || state == "owned-ro" }
    func matches(_ other:Drive) -> Bool {
        node == other.node && location == "extern" && other.location == "extern" &&
        uuid == other.uuid && partition == other.partition && bytes == other.bytes
    }
    func arguments(_ command:String) -> [String] {
        var args=[command,node,"--snapshot",snapshot]
        if uuid != "-" { args += ["--expect-uuid",uuid] }
        if mountedByApp && ["copy","test","unmount","eject"].contains(command) {
            args += ["--expect-session",path]
        }
        return args
    }
}

extension Engine {
    static var changed:ResultText { ResultText(code:4, text:tr("Laufwerk oder Einbindung hat sich geändert. Prüfe die Auswahl erneut. Es werden keine weiteren Dateien kopiert.", "The drive or mount changed. Check your selection. No further files will be copied.")) }

    // Im Vordergrundprozess von NTFS-RW anfragen, bevor das System den
    // Verwaltungsauftrag startet. Das Öffnen allein schreibt keine Bytes.
    // Ein POSIX-EACCES am Blockgerät ist für normale Konten möglich. Erst
    // der autorisierte NTFS-Auftrag kann dann den Gerätezugriff bestätigen.
    static func prepareAccess(_ d:Drive, forWriting:Bool) -> ResultText {
        guard d.permits("access") else { return changed }
        let raw=d.state == "offline"
        let target=raw ? d.node : d.path
        if !raw {
            let url=URL(fileURLWithPath:target,isDirectory:true)
            guard target.hasPrefix("/Volumes/"),
                  url.standardizedFileURL.deletingLastPathComponent().path == "/Volumes",
                  !target.dropFirst(9).contains("/"), target != "/Volumes/..",
                  target != "/Volumes/.", target.count > 9 else { return changed }
        }
        // Unmontiert nur diesen Geräteknoten ohne O_CREAT oder O_TRUNC
        // öffnen und sofort schließen. Bei einem macOS-Lesemount reicht
        // hier das Stammverzeichnis. Keine anderen Volumes durchsehen.
        let kind:Int32 = raw ? (forWriting ? O_RDWR : O_RDONLY) : (O_RDONLY | O_DIRECTORY)
        let flags:Int32 = kind | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK
        let (fd,n)=target.withCString { pointer -> (Int32,Int32) in
            let descriptor=Darwin.open(pointer,flags)
            return (descriptor,errno)
        }
        if fd >= 0 {
            guard Darwin.close(fd) == 0 else {
                return ResultText(code:5,text:tr("Systemzugriff konnte nicht sauber beendet werden. Laufwerk angeschlossen lassen.", "Could not end system access cleanly. Keep the drive connected."))
            }
            return ResultText(code:0,text:raw ? tr("Geräteknoten in NTFS-RW geöffnet und geschlossen. Keine Daten geschrieben.", "NTFS-RW opened and closed the device. No data was written.") :
                tr("NTFS-RW konnte den Volume-Ordner öffnen. Die Karte blieb unverändert. Der direkte Gerätezugriff wird beim Einhängen geprüft.", "NTFS-RW opened the volume folder without changing the card. Direct device access is checked during mounting."))
        }
        if raw && n == EACCES {
            return ResultText(code:0,text:tr("Zum Öffnen des Geräts benötigt NTFS-RW den macOS-Administratordialog. Die Geräteprüfung folgt.", "macOS needs administrator approval to open this device. The device check follows."))
        }
        if n == EPERM || n == EACCES {
            return ResultText(code:8,text:tr("macOS verweigert NTFS-RW den Zugriff auf \(d.node). In „Dateien & Ordner“ die Freigabe für Wechselmedien prüfen. Kein Schreibversuch.", "macOS denied access to \(d.node). Check removable volume access under Files & Folders. No write attempted."))
        }
        if n == EBUSY { return ResultText(code:5,text:tr("Das Gerät ist belegt. Geöffnete Dateien schließen und erneut prüfen.", "Device busy. Close open files and check again.")) }
        if n == EROFS { return ResultText(code:6,text:tr("Schreibschutz gemeldet. Bitte die Karte und den Schalter des Adapters prüfen.", "Write protection detected. Check the card and the adapter lock switch.")) }
        return ResultText(code:4,text:tr("Zugriff auf \(d.node) nicht möglich. \(String(cString:strerror(n))) (\(n)). Auswahl erneut prüfen.", "Cannot access \(d.node). \(String(cString:strerror(n))) (\(n)). Check your selection."))
    }

    static func unique(_ d:Drive, in list:[Drive]) -> Drive? {
        let matches=list.filter { $0.node == d.node }
        guard matches.count == 1, let actual=matches.first, d.matches(actual) else { return nil }
        return actual
    }

    // Nur nach einer tatsächlich verweigerten Trennung eines FUSE-T-
    // Netzwerkvolumes. Niemals einen Elternordner oder die lokale Platte
    // an FileManager weiterreichen. Kein "force", kein Auswerfen per URL.
    private final class DetachReply: @unchecked Sendable {
        let signal=DispatchSemaphore(value:0)
        var error:String?
    }
    static func disconnect(_ d:Drive, action:String, progress:(String)->Void) -> ResultText {
        let flags=action=="eject" ? ["--whole-disk"] : []
        let first=execute(d.arguments(action)+flags,admin:true)
        guard first.code==5, d.mountedByApp, d.owner=="fuse-t", d.uuid != "-",
              first.text.contains("umount: unmount("+d.path+"): Operation not permitted"),
              !Thread.isMainThread, let current=unique(d,in:scan().0),
              current.snapshot==d.snapshot, current.path==d.path, current.owner==d.owner,
              d.path.hasPrefix("/Volumes/NTFS-"+String(d.node.dropFirst(5))+"."),
              d.path.range(of:#"^/Volumes/NTFS-disk[0-9]+(s[0-9]+)?\.[a-zA-Z0-9]{8}$"#,options:.regularExpression) != nil
        else { return first }
        let url=URL(fileURLWithPath:d.path,isDirectory:true)
        guard let values=try? url.resourceValues(forKeys:[.volumeURLKey,.isSymbolicLinkKey]),
              values.isSymbolicLink==false, values.volume?.standardizedFileURL.path==d.path
        else { return first }
        progress(tr("macOS trennt das FUSE-T-Volume …", "macOS is unmounting the FUSE-T volume …"))
        let reply=DetachReply()
        DispatchQueue.main.async {
            FileManager.default.unmountVolume(at:url,options:[]) { error in
                reply.error=error?.localizedDescription
                reply.signal.signal()
            }
        }
        reply.signal.wait()
        if let message=reply.error {
            return ResultText(code:5,text:first.text+"\nmacOS · "+message+tr("\nNicht abziehen.", "\nDo not unplug."))
        }
        // Erst nach Freigabe und erneuter Prüfung der alten Sitzung darf
        // die CLI den Eintrag entfernen und gegebenenfalls auswerfen.
        for _ in 0..<4 {
            guard let next=unique(d,in:scan().0) else { break }
            if next.state=="stale" && next.owner==d.owner {
                let args=next.arguments(action)+["--expect-session",d.path]+flags
                let result=execute(args,admin:true)
                return ResultText(code:result.code,text:tr("FUSE-T über macOS getrennt.\n", "macOS unmounted FUSE-T.\n")+result.text)
            }
            if next.snapshot != d.snapshot || next.path != d.path { break }
            Thread.sleep(forTimeInterval:0.35)
        }
        return ResultText(code:5,text:tr("Trennung nicht abschließend bestätigt. Aktualisieren und Auswerfen prüfen. Nicht abziehen.", "Could not confirm disconnection. Refresh and check ejection. Do not unplug."))
    }

    static func perform(_ job:Job, chooseDestination:(Drive)->CopyFolder?, progress:@escaping (String)->Void) -> ResultText {
        let d=job.drive, a=job.action
        guard d.permits(a), ["fuse-t","macfuse"].contains(job.backend),
              job.needsCopy == !job.files.isEmpty else { return changed }
        if a == "preview" {
            return execute(d.arguments("mount")+["--backend",job.backend,"--dry-run"])
        }
        if a == "unmount" || a == "eject" {
            return disconnect(d,action:a,progress:progress)
        }
        if a == "test" { return execute(d.arguments("test")) }

        progress(tr("Prüfe das ausgewählte Laufwerk …", "Checking the selected drive …"))
        guard let fresh=unique(d,in:scan().0), fresh.snapshot == d.snapshot,
              fresh.path == d.path, fresh.owner == d.owner, fresh.permits(a) else { return changed }
        var target=fresh, info=""
        if job.needsMount || a=="access" || a=="probe" {
            progress(tr("Zugriff für NTFS-RW anfragen …", "Requesting access for NTFS-RW …"))
            let attempt=prepareAccess(fresh,forWriting:job.needsMount)
            if attempt.code != 0 { return attempt }
            info=attempt.text+"\n"
            if a=="access" && fresh.state != "offline" {
                guard let after=unique(fresh,in:scan().0), after.snapshot == fresh.snapshot,
                      after.path == fresh.path else { return changed }
                return attempt
            }
            let cmd=job.needsMount ? "mount" : "probe"
            progress(job.needsMount ? tr("Administratorfreigabe, Einhängen und Schreibtest …", "Requesting administrator approval, mounting and testing …") : tr("Lesezugriff mit NTFS-3G prüfen …", "Checking read access with NTFS-3G …"))
            let driverArgs=fresh.arguments(cmd)+["--backend",job.backend]+job.mountOptions
            let result=execute(driverArgs,admin:true)
            info+=result.text
            let pending=result.code==9 && job.backend=="fuse-t" && job.needsMount
            if (result.code != 0 && !pending) || !job.needsMount {
                return ResultText(code:result.code,text:info)
            }
            let prefix=pending ? "NTFS-RW-GUI-PENDING " : "NTFS-RW-GUI-MOUNT "
            let markers=result.text.components(separatedBy:"\n").filter { $0.hasPrefix(prefix) }
            guard markers.count==1, let marker=markers.first else {
                return ResultText(code:4,text:info+tr("\nKeine eindeutige Sitzungsbestätigung. Angeschlossen lassen und aktualisieren.", "\nCould not confirm the session. Keep the drive connected and refresh."))
            }
            progress(tr("Prüfe Sitzung und Mountpunkt vor dem Schreibtest …", "Checking the session and mount point before writing …"))
            var confirmed:Drive?
            for pass in 0..<10 {
                if pass>0 { Thread.sleep(forTimeInterval:0.5) }
                let scanResult=scan()
                guard let mounted=unique(fresh,in:scanResult.0) else { break }
                if mounted.state=="stale" && mounted.owner==job.backend { continue }
                guard mounted.state=="owned-rw", mounted.owner==job.backend,
                      mounted.path.hasPrefix("/Volumes/NTFS-"), marker==prefix+mounted.path else { break }
                confirmed=mounted
                break
            }
            guard let mounted=confirmed else {
                return ResultText(code:10,text:info+tr("\nSitzung nicht eindeutig bestätigt. Kein Schreibtest und keine Kopie. Angeschlossen lassen, ⌘R drücken und Status prüfen.", "\nSession not confirmed. No write test or copy. Stay connected, press ⌘R and check the status."))
            }
            if pending { info+=tr("\nVerzögerten Schreibmount bestätigt.", "\nDelayed write mount confirmed.") }
            target=mounted
            info+="\n"
        }
        if job.needsMount || job.needsCopy {
            progress(tr("Schreibtest als angemeldeter Benutzer …", "Testing write access as the signed-in user …"))
            let check=execute(target.arguments("test"))
            info+=tr("Schreibtest im App-Kontext · ", "App write test · ")+check.text+"\n"
            if check.code != 0 {
                return ResultText(code:9,text:info+tr("Keine Kopie. Die Einbindung kann noch aktiv sein. Dateien schließen und in NTFS-RW auswerfen. Nicht abziehen.", "No copy. The mount may still be active. Close files and eject in NTFS-RW. Do not unplug."))
            }
            if !job.needsCopy { return ResultText(code:0,text:info) }
        }
        guard job.needsCopy, target.permits("transfer"), target.matches(d) else { return changed }
        progress(tr("Zielordner auswählen …", "Select destination …"))
        guard let folder=chooseDestination(target) else {
            return ResultText(code:-128,text:info+tr("Kopie abgebrochen. Das Volume bleibt eingebunden.", "Copy cancelled. The volume is still mounted."))
        }
        func currentTarget()->Bool {
            guard let fresh=unique(target,in:scan().0), fresh.snapshot==target.snapshot,
                  fresh.path==target.path, fresh.owner==target.owner,
                  let now=CopyFolder(fresh,folder.path) else { return false }
            return folder.same(now)
        }
        guard currentTarget() else { return changed }
        let names=job.files.map { URL(fileURLWithPath:$0).lastPathComponent }
        guard Set(names.map { $0.precomposedStringWithCanonicalMapping.lowercased() }).count==names.count else {
            return ResultText(code:7,text:info+tr("Gleichnamige Dateien in der Auswahl. Keine Kopie.", "Duplicate names in the selection. Nothing copied."))
        }
        for name in names where !folder.free(name) {
            return ResultText(code:7,text:info+tr("Name belegt oder Ziel nicht prüfbar · ", "Name taken or destination unavailable · ")+name+"\n"+folder.path+tr("\nKeine Datei ersetzt.", "\nNo files replaced."))
        }
        progress(tr("Kopiere und vergleiche die Dateiinhalte …", "Copying and comparing file contents …"))
        var copyArgs=target.arguments("copy")
        for path in job.files { copyArgs += ["--file",path] }
        let copied=execute(copyArgs,progress:progress)
        guard copied.code==0 else { return ResultText(code:copied.code,text:info+copied.text) }
        let prefix="Zielordner · "+target.path+"/"
        let lines=copied.text.components(separatedBy:"\n")
        guard let line=lines.last(where:{$0.hasPrefix(prefix)}) else {
            return ResultText(code:7,text:info+tr("Zwischenablage auf der Karte prüfen.\n", "Check the temporary folder on the card.\n")+copied.text)
        }
        let leaf=String(line.dropFirst(prefix.count))
        let temp=target.path+"/"+leaf
        func partial(_ why:String)->ResultText {
            ResultText(code:7,text:info+why+tr("\nOriginale behalten. Bereits abgelegte Dateien und Zwischenordner prüfen.\n", "\nKeep your originals. Check the destination and temporary folder.\n")+folder.path+"\n"+temp)
        }
        guard leaf.range(of:#"^NTFS-Import-[0-9]{8}-[0-9]{6}-[0-9]+-[0-9]+$"#,options:.regularExpression) != nil,
              currentTarget(), let root=CopyFolder(target,target.path),
              let stage=CopyFolder(target,temp), !stage.same(folder) else { return partial(tr("Ziel geändert.", "Destination changed.")) }
        progress(tr("Lege geprüfte Dateien im Zielordner ab …", "Moving verified files into the destination …"))
        for name in names {
            if let error=folder.publish(name,from:stage) { return partial(error) }
        }
        guard currentTarget(), let check=CopyFolder(target,temp), check.same(stage),
              unlinkat(root.fd,leaf,AT_REMOVEDIR)==0 else {
            return partial(tr("Dateien übertragen. Leeren Zwischenordner oder Ziel prüfen.", "Files transferred. Check the empty temporary folder or destination."))
        }
        return ResultText(code:0,text:info+tr("Kopie geprüft · \(names.count) Datei(en)\nZielordner · ", "Copy verified · \(names.count) file(s)\nDestination · ")+folder.path)

    }
}

final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    private var window: NSWindow!
    private var browser: WKWebView!
    private let queue = DispatchQueue(label:"local.ntfs-rw.queue",qos:.userInitiated)
    private var drives=[Drive]()
    private var busy=false, activeJob=false, initialized=false
    private var backend="fuse-t"
    private var diagnostic=ResultText(code:-1,text:"")
    private var timer: Timer?
    private var scheduled: DispatchWorkItem?

    // Finder / Dock. Keine Pfade aus WebKit, keine automatische Einbindung.
    // Finder kann Dateien schon vor dem ersten vollständigen Scan liefern.
    private var incoming:[String]?
    private var choosingDrop=false
    private func serviceFiles(_ board:NSPasteboard)->[String] {
        let type=NSPasteboard.PasteboardType("NSFilenamesPboardType")
        if let paths=board.propertyList(forType:type) as? [String], !paths.isEmpty { return paths }
        let urls=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL]
        return urls?.map { $0.path } ?? []
    }
    @objc(copyToNTFS:userData:error:)
    func copyToNTFS(_ board:NSPasteboard,userData:String?,error:AutoreleasingUnsafeMutablePointer<NSString?>) {
        if !enqueue(serviceFiles(board)) { error.pointee=tr("Auswahl prüfen und laufenden Vorgang abschließen.", "Check your selection and wait for any active task to finish.") as NSString }
    }
    @objc(rememberNTFSTarget:userData:error:)
    func rememberNTFSTarget(_ board:NSPasteboard,userData:String?,error:AutoreleasingUnsafeMutablePointer<NSString?>) {
        let paths=serviceFiles(board)
        guard paths.count==1, let path=paths.first, !activeJob, !choosingDrop else {
            error.pointee=tr("Bitte einen einzelnen Ordner auf der beschreibbaren Karte wählen.", "Select a single folder on the writable card.") as NSString
            return
        }
        queue.async {
            let cards=Engine.scan().0.filter { $0.permits("transfer") && $0.uuid != "-" }
            let candidates=cards.filter { path==$0.path || path.hasPrefix($0.path+"/") }
            DispatchQueue.main.async {
                NSApp.activate(ignoringOtherApps:true)
                let alert=NSAlert()
                guard candidates.count==1, let d=candidates.first,
                      cards.filter({$0.uuid==d.uuid}).count==1, let folder=CopyFolder(d,path) else {
                    alert.messageText=tr("Ziel nicht verfügbar", "Destination unavailable")
                    alert.informativeText=tr("Wähle einen Ordner auf einer eindeutig zugeordneten Karte mit aktivem NTFS-RW-Schreibzugriff.", "Choose a folder on an identifiable card with NTFS-RW write access enabled.")
                    alert.runModal()
                    return
                }
                alert.messageText=tr("Zielordner für diese Karte merken?", "Remember this folder for this card?")
                alert.informativeText=path+"\n"+d.uuid
                alert.addButton(withTitle:tr("Merken", "Remember"))
                alert.addButton(withTitle:tr("Abbrechen", "Cancel"))
                if alert.runModal() == .alertFirstButtonReturn { folder.remember(d) }
            }
        }
    }

    private func chooseDestination(_ d:Drive)->CopyFolder? {
        NSApp.activate(ignoringOtherApps:true)
        let panel=NSOpenPanel()
        panel.title=tr("Zielordner auf ", "Destination on ")+d.displayName
        panel.canChooseDirectories=true
        panel.canChooseFiles=false
        panel.canCreateDirectories=false
        panel.allowsMultipleSelection=false
        panel.resolvesAliases=false
        panel.prompt=tr("Hierhin kopieren", "Copy here")
        let preferred=CopyFolder.preferred(d)
        let initial=CopyFolder(d,preferred)?.path ?? d.path
        panel.directoryURL=URL(fileURLWithPath:initial,isDirectory:true)
        panel.message=(initial==preferred ? "" : tr("Gespeicherter Ordner fehlt. Bitte neu wählen.\n", "Saved folder unavailable. Choose a new destination.\n")) +
            tr("Wähle das Hauptverzeichnis oder einen Ordner auf ", "Select the root or a folder on ")+d.node+tr(". Die Auswahl wird für diese Karte vorgemerkt. Vorhandene Dateien bleiben erhalten.", ". This choice will be saved for this card. Existing files are preserved.")
        let choice=NSAlert()
        choice.messageText=tr("Wohin kopieren?", "Where should the files go?")
        choice.informativeText=tr("Karte · ", "Card · ")+d.node+"\n"+d.path+tr("\n\nVorauswahl im Ordnerdialog\n", "\n\nPreselected folder\n")+initial
        choice.addButton(withTitle:tr("Ordner wählen …", "Choose folder …"))
        choice.addButton(withTitle:tr("Hauptverzeichnis", "Volume root"))
        choice.addButton(withTitle:tr("Abbrechen", "Cancel")).keyEquivalent="\u{1b}"
        let answer=choice.runModal()
        guard answer == .alertFirstButtonReturn || answer == .alertSecondButtonReturn else { return nil }
        var useRoot=answer == .alertSecondButtonReturn
        while useRoot || panel.runModal() == .OK {
            let path=useRoot ? d.path : (panel.url?.path ?? "")
            useRoot=false
            var reason=tr("Unterordner, Verknüpfung oder Dateisystem prüfen.", "Check the subfolder, link or file system.")
            if let folder=CopyFolder(d,path,report:{ reason=$0 }) {
                folder.remember(d)
                return folder
            }
            let a=NSAlert()
            a.messageText=tr("Ordner nicht verfügbar", "Folder unavailable")
            a.informativeText=tr("\(reason)\n\nAuswahl · \(path)\nMountpunkt · \(d.path)", "\(reason)\n\nSelection · \(path)\nMount point · \(d.path)")
            a.addButton(withTitle:tr("Erneut wählen", "Choose again"))
            a.addButton(withTitle:tr("Abbrechen", "Cancel"))
            if a.runModal() != .alertFirstButtonReturn { break }
            panel.directoryURL=URL(fileURLWithPath:d.path,isDirectory:true)
        }
        return nil
    }

    func application(_ sender:NSApplication, openFiles filenames:[String]) {
        sender.reply(toOpenOrPrint:enqueue(filenames) ? .success : .failure)
    }
    private func enqueue(_ filenames:[String])->Bool {
        guard (!busy || !initialized || !activeJob && window?.attachedSheet == nil && NSApp.modalWindow == nil), !activeJob, !choosingDrop, incoming == nil, !filenames.isEmpty,
              filenames.allSatisfy({ $0.hasPrefix("/") && $0.rangeOfCharacter(from:.controlCharacters) == nil }),
              filenames.reduce(0,{ $0 + $1.utf8.count + 24 }) < 120000 else {
            NSSound.beep()
            return false
        }
        incoming=filenames
        // Empfang in die lokale Bestätigungsliste. Das Kopierergebnis
        // erscheint erst nach der ausdrücklichen Bestätigung in der App.
        if initialized && !busy { refresh() }
        return true
    }

    private func offerDrop() {
        guard !busy, !choosingDrop, let files=incoming else { return }
        incoming=nil
        choosingDrop=true
        busy=true
        defer { choosingDrop=false; if !activeJob { busy=false } }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        func stop(_ message:String) {
            let alert=NSAlert()
            alert.messageText=tr("Keine Dateien kopiert", "No files copied")
            alert.informativeText=message
            alert.runModal()
        }
        let targets=drives.filter { $0.permits("transfer") && $0.uuid != "-" && $0.path.hasPrefix("/Volumes/NTFS-") }
        guard !targets.isEmpty else {
            stop(tr("Aktiviere zuerst den Schreibzugriff auf ein externes NTFS-Volume mit UUID. Ziehe die Dateien anschließend erneut auf das App-Symbol.", "Enable write access on an external NTFS volume with a UUID first. Then drop the files on the app icon again."))
            return
        }
        let urls=files.map { URL(fileURLWithPath:$0,isDirectory:false) }
        guard Set(urls.map { $0.lastPathComponent.precomposedStringWithCanonicalMapping.lowercased() }).count==files.count else {
            stop(tr("Die Auswahl enthält gleichnamige Dateien. Bitte getrennt übertragen.", "Some files have the same name. Transfer them separately."))
            return
        }
        let alert=NSAlert()
        alert.messageText=files.count==1 ? tr("Eine Datei übertragen?", "Transfer one file?") : tr("\(files.count) Dateien übertragen?", "Transfer \(files.count) files?")
        alert.informativeText=tr("Prüfe die Quelldateien und das Ziel. NTFS-RW kopiert die Inhalte ohne Mac-Metadaten in den anschließend gewählten Zielordner und vergleicht sie byteweise. Die Originale bleiben erhalten.", "Check the files and target. NTFS-RW copies file contents without Mac metadata to the folder you choose next and verifies every byte. Your originals stay in place.")
        let box=NSView(frame:NSRect(x:0,y:0,width:440,height:180))
        let picker=NSPopUpButton(frame:NSRect(x:0,y:0,width:440,height:28),pullsDown:false)
        picker.addItem(withTitle:tr("Zielvolume auswählen …", "Select destination volume …"))
        for d in targets { picker.addItem(withTitle:"\(d.node)  ·  \(d.displayName.prefix(25))  ·  \(d.uuid)") }
        picker.selectItem(at:targets.count==1 ? 1 : 0)
        let scroll=NSScrollView(frame:NSRect(x:0,y:37,width:440,height:138))
        scroll.hasVerticalScroller=true
        scroll.borderType = .bezelBorder
        let paths=NSTextView(frame:NSRect(origin:.zero,size:scroll.contentSize))
        paths.isEditable=false
        paths.isRichText=false
        paths.isVerticallyResizable=true
        paths.autoresizingMask=[.width]
        paths.textContainer?.widthTracksTextView=true
        paths.string=files.joined(separator:"\n")
        scroll.documentView=paths
        box.addSubview(scroll)
        box.addSubview(picker)
        alert.accessoryView=box
        alert.addButton(withTitle:tr("Zielordner wählen …", "Choose destination …")).keyEquivalent=""
        alert.addButton(withTitle:tr("Abbrechen", "Cancel")).keyEquivalent="\r"
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let index=picker.indexOfSelectedItem-1
        guard targets.indices.contains(index) else { stop(tr("Bitte beim Ablegen ein Zielvolume auswählen.", "Select a destination volume for this transfer.")); return }
        let d=targets[index]
        for u in urls {
            guard !u.standardizedFileURL.path.hasPrefix(d.path+"/"),
                  let props=try? u.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.isAliasFileKey]),
                  props.isRegularFile==true, props.isSymbolicLink==false, props.isAliasFile != true else {
                stop(tr("Wähle reguläre Dateien vom Mac. Ordner zuerst im Finder komprimieren. Links, Aliasse und Dateien vom Ziel sind ausgeschlossen.", "Choose regular files on your Mac. Compress folders in Finder first. Links, aliases and files on the destination are excluded."))
                return
            }
        }
        send(["selected":d.snapshot])
        busy=false
        refresh(job:Job(action:"transfer",drive:d,backend:backend,files:files,finderCompat:false))
    }

    private func installMenus() {
        let menu = NSMenu(), appItem = NSMenuItem(), editItem = NSMenuItem()
        menu.addItem(appItem); menu.addItem(editItem)
        let appMenu=NSMenu(title:"NTFS-RW"), edit=NSMenu(title:tr("Bearbeiten", "Edit"))
        appItem.submenu=appMenu; editItem.submenu=edit
        appMenu.addItem(withTitle:tr("Aktualisieren", "Refresh"),action:#selector(manualRefresh),keyEquivalent:"r").target=self
        appMenu.addItem(withTitle:tr("Fenster schließen", "Close Window"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:tr("NTFS-RW beenden", "Quit NTFS-RW"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        edit.addItem(withTitle:tr("Kopieren", "Copy"),action:Selector(("copy:")),keyEquivalent:"c")
        edit.addItem(withTitle:tr("Alles auswählen", "Select All"),action:Selector(("selectAll:")),keyEquivalent:"a")
        NSApp.mainMenu=menu
    }

    func applicationDidFinishLaunching(_ note:Notification) {
        installMenus()
        NSApp.servicesProvider=self

        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(self,name:"ntfs")
        config.userContentController.addUserScript(WKUserScript(source:"window.ntfsDesktop=true;",injectionTime:.atDocumentStart,forMainFrameOnly:true))
        browser=WKWebView(frame:.zero,configuration:config)
        browser.navigationDelegate=self
        browser.allowsBackForwardNavigationGestures=false
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:932,height:630),
            styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.title="NTFS-RW 1.7.0"
        window.contentMinSize=NSSize(width:795,height:555)
        window.contentView=browser
        window.delegate=self
        window.isReleasedWhenClosed=false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        browser.loadHTMLString(Assets.ui,baseURL:nil)
        let center=NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            center.addObserver(self,selector:#selector(changed(_:)),name:name,object:nil)
        }
        timer=Timer.scheduledTimer(withTimeInterval:24,repeats:true) { [weak self] _ in
            if NSApp.isActive { self?.refresh() }
        }
    }
    func webView(_ webView:WKWebView, decidePolicyFor action:WKNavigationAction,
                 decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
        let local = (action.request.url?.absoluteString ?? "about:blank") == "about:blank"
        decisionHandler(local && action.navigationType == .other ? .allow : .cancel)
    }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView) {
        initialized=false
        webView.loadHTMLString(Assets.ui,baseURL:nil)
    }
    @objc func changed(_ note:Notification) {
        DispatchQueue.main.async {
            self.scheduled?.cancel()
            let update=DispatchWorkItem { [weak self] in self?.refresh() }
            self.scheduled=update
            DispatchQueue.main.asyncAfter(deadline:.now()+0.9, execute:update)
        }
    }
    @objc func manualRefresh() { refresh(check:true) }
    func applicationDidBecomeActive(_ note:Notification) { refresh() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
    func windowShouldClose(_ sender:NSWindow) -> Bool { if activeJob { NSSound.beep() }; return !activeJob }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        if activeJob { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }

    private func sendLanguage() {
        send(["language":UILanguage.english ? "en" : "de","preference":UILanguage.choice])
    }

    private func send(_ payload:[String:Any]) {
        guard initialized, let data=try? JSONSerialization.data(withJSONObject:payload) else { return }
        let json=String(decoding:data,as:UTF8.self)
        browser.evaluateJavaScript("window.ntfsRender(\(json))",completionHandler:nil)
    }
    private func refresh(check:Bool=false, show:Bool=false, job:Job?=nil) {
        guard !busy && initialized else { return }
        busy=true
        activeJob=job != nil
        let driver=backend
        let previous=diagnostic
        send(["busy":job?.action ?? (show ? "doctor" : "refresh"),"phase":""])
        queue.async {
            var event:[String:Any]?
            if let j=job {
                let output=Engine.perform(j,chooseDestination:{ drive in
                    DispatchQueue.main.sync { self.chooseDestination(drive) }
                }) { stage in
                    DispatchQueue.main.async { self.send(["phase":stage]) }
                }
                event=output.event(j.eventName)
            }
            let diag=check ? Engine.execute(["doctor","--backend",driver]) : previous
            if show { event=diag.event("doctor") }
            let (items,warning)=Engine.scan()
            let completedEvent = event
            DispatchQueue.main.async {
                self.drives=items
                self.diagnostic=diag
                self.busy=false
                self.activeJob=false
                var state:[String:Any]=["busy":"","phase":"","drives":items.map{$0.json},"driver":driver,
                    "ready":diag.code==0,"diagnostic":diag.text,"warning":warning]
                if let e=completedEvent { state["event"]=e }
                self.send(state)
                self.offerDrop()
            }
        }
    }

    // Der Webinhalt sendet nur einen Aktionsnamen und den Schlüssel einer
    // Zeile. Pfade, Rechte und Befehlsargumente bestimmt ausschließlich Swift.
    func userContentController(_ userContentController:WKUserContentController,didReceive message:WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let data=message.body as? [String:String],
              let a=data["action"] else { return }
        if a=="start" {
            initialized=true
            sendLanguage()
            refresh(check:true)
            return
        }
        if a=="language" {
            if !busy && !activeJob && !choosingDrop, let value=data["value"], ["system","de","en"].contains(value) {
                UserDefaults.standard.set(value,forKey:UILanguage.key)
                installMenus()
                sendLanguage()
                refresh()
            } else { sendLanguage() }
            return
        }
        guard !busy else { return }
        if a=="refresh" { refresh(check:true); return }
        if a=="doctor" { refresh(check:true,show:true); return }
        if a=="backend", let b=data["value"], ["fuse-t","macfuse"].contains(b) {
            backend=b; refresh(check:true); return
        }
        if a=="settings" {
            // Festes Ziel. WebKit darf keine eigene URL übergeben.
            if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"),
               NSWorkspace.shared.open(url) { return }
            if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security") {
                _ = NSWorkspace.shared.open(url)
            }
            return
        }
        if a=="reveal" {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
            return
        }
        guard let d=drives.first(where:{$0.snapshot==data["key"]}) else { refresh(); return }
        if a=="copy" {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(d.uuid == "-" ? d.node : d.uuid,forType:.string)
            return
        }
        if a=="finder" {
            let url=URL(fileURLWithPath:d.path,isDirectory:true)
            var directory:ObjCBool=false
            guard d.path.hasPrefix("/Volumes/"), d.state != "conflict",
                  url.standardizedFileURL.deletingLastPathComponent().path == "/Volumes",
                  FileManager.default.fileExists(atPath:d.path,isDirectory:&directory),directory.boolValue,
                  (try? url.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true,
                  NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath:url.path) else {
                send(["event":ResultText(code:1,text:tr("Ordner nicht erreichbar. Laufwerk und Zugriffsrechte prüfen.", "Folder unavailable. Check the drive and permissions.")).event(a)])
                return
            }
            return
        }
        let requiresDriver = ["mount","importFiles","probe"].contains(a) || (a=="access" && d.state=="offline")
        guard d.permits(a), !requiresDriver || diagnostic.code==0 else { refresh(check:true); return }
        var finderCompat=false
        var files=[String]()
        let who="\(d.displayName.prefix(64))  ·  \(d.node)\n\(d.uuid == "-" ? tr("Keine Volume-UUID", "No volume UUID") : d.uuid)"
        if a=="transfer" || a=="importFiles" {
            // Ausschließlich der native Dialog liefert Dateipfade. Bis zum
            // Bestätigen des Ziels sind weder Mount noch Kopie erlaubt.
            let panel=NSOpenPanel()
            panel.title=tr("Dateien zum Kopieren auswählen", "Select files to copy")
            panel.message=tr("Ziel · ", "Destination · ")+who+tr("\n\nKopiert die Inhalte in den anschließend gewählten Zielordner und prüft jede Datei. Die Originale bleiben auf dem Mac. Keine Mac-Metadaten.", "\n\nChoose a destination next. Every file will be verified. Originals remain on your Mac. Mac metadata is omitted.")
            panel.prompt=tr("Weiter", "Continue")
            panel.canChooseDirectories=false
            panel.canChooseFiles=true
            panel.allowsMultipleSelection=true
            panel.resolvesAliases=false
            panel.treatsFilePackagesAsDirectories=true
            busy=true
            let chosen=panel.runModal()
            busy=false
            guard chosen == .OK, !panel.urls.isEmpty else { return }
            guard panel.urls.allSatisfy({ $0.isFileURL && $0.path.hasPrefix("/") }) else { return }
            files=panel.urls.map { $0.path }
            if d.path.hasPrefix("/Volumes/") && files.contains(where:{ $0.hasPrefix(d.path+"/") }) {
                send(["event":ResultText(code:4,text:tr("Wähle Dateien vom Mac. Eine Quelle liegt auf dem gewählten Ziellaufwerk. Das Volume bleibt unverändert.", "Choose files on your Mac. One source is already on the destination drive. The volume is unchanged.")).event("transfer")])
                return
            }
            let names=Set(panel.urls.map { $0.lastPathComponent.precomposedStringWithCanonicalMapping.lowercased() })
            guard names.count == files.count, files.reduce(0,{ $0 + $1.utf8.count + 24 }) < 120000 else {
                send(["event":ResultText(code:2,text:tr("Bitte unterschiedliche Dateinamen wählen und sehr große Auswahlen auf mehrere Durchgänge verteilen. Es wurde noch nichts kopiert.", "Select files with distinct names and split large selections into batches. Nothing copied.")).event("transfer")])
                return
            }
        }
        if a != "preview" && a != "transfer" {
            let test=tr("Schließe offene Dateien und sichere wichtige Daten. NTFS-RW fragt den Zugriff auf das Wechselmedium an, aktiviert den Schreibzugriff und prüft ihn mit einer temporären Datei.", "Close open files and back up your data. NTFS-RW requests access to the removable volume, enables writing and checks it with a temporary file.")
            let count=files.count == 1 ? tr("1 Datei", "1 file") : tr("\(files.count) Dateien", "\(files.count) files")
            let read=tr("Die App prüft die ausgehängte Partition mit Administratorfreigabe. Sie bleibt ausgehängt. Es wird keine Testdatei angelegt.", "The app checks the unmounted partition with administrator approval. It remains unmounted. No test file is created.")
            let prompts = [
                "access":(tr("Zugriff prüfen", "Check access"),d.state=="offline" ? read : tr("NTFS-RW öffnet den Volume-Ordner, damit macOS nach dem Zugriff fragen kann. Das Volume bleibt eingehängt. Dateien bleiben unverändert.", "NTFS-RW opens the volume folder so macOS can request access. The volume remains mounted. Files stay unchanged.")),
                "probe":(tr("Lesezugriff prüfen", "Check read access"),read),
                "mount":(tr("Schreibzugriff aktivieren", "Enable write access"),test),
                "importFiles":(tr("Aktivieren und kopieren", "Enable and copy"),test+tr("\n\nAnschließend werden \(count) in den anschließend gewählten Zielordner kopiert und mit dem Original verglichen.", "\n\nThe app will copy \(count) to the folder you choose next and compare the copies with the originals.")),
                "unmount":(tr("Volume aushängen", "Unmount volume"),tr("Schließe alle geöffneten Dateien auf diesem Volume.", "Close all open files on this volume.")),
                "test":(tr("Schreibtest starten", "Run write test"),tr("Die App legt einen Testordner mit einer Textdatei an, prüft den Inhalt und entfernt beides.", "The app creates a folder and a text file, checks the contents and removes both.")),
                "eject":(tr("Laufwerk auswerfen", "Eject drive"),tr("Alle Volumes auf diesem Laufwerk werden getrennt. Beende zuerst sämtliche Kopiervorgänge.", "All volumes on this drive will be unmounted. Finish any transfers first."))]
            guard let (title,details)=prompts[a] else { return }
            let dialog=NSAlert()
            dialog.messageText=title+"?"
            let recovery=d.state=="native-stale" && a != "access" ? tr("\n\nNach dem Aushängen prüft die App den alten FUSE-T-Eintrag. Sie entfernt ihn nur bei freiem Gerät und bestätigter Identität.", "\n\nAfter unmounting, the app checks the old FUSE-T record. It removes it only if the device is free and its identity matches.") : ""
            dialog.informativeText=who+"\n\n"+details+recovery
            let finderSwitch=NSButton(checkboxWithTitle:tr("Finder-Kompatibilität für diese Sitzung", "Finder compatibility for this session"),target:nil,action:nil)
            if a=="mount" && backend=="fuse-t" {
                finderSwitch.state = .off
                finderSwitch.sizeToFit()
                dialog.accessoryView=finderSwitch
                dialog.informativeText += tr("\n\nBei Kopierfehlern im Finder kannst du erweiterte NFS-Attribute für diesen Mount abschalten. Dabei können zusätzliche ._-Dateien entstehen.", "\n\nFor Finder copy errors, you can disable extended NFS attributes for this mount. This can create additional ._ files.")
            }
            dialog.alertStyle = a=="eject" ? .warning : .informational
            dialog.addButton(withTitle:title).keyEquivalent=""
            dialog.addButton(withTitle:tr("Abbrechen", "Cancel")).keyEquivalent="\r"
            busy=true
            let confirmed=dialog.runModal() == .alertFirstButtonReturn
            busy=false
            if !confirmed { return }
            finderCompat = a=="mount" && backend=="fuse-t" && finderSwitch.state == .on
        }
        let job=Job(action:a,drive:d,backend:backend,files:files,finderCompat:finderCompat)
        refresh(check:job.needsMount,job:job)
    }
}

// Optionaler Entwicklertest. Der Bauhelfer führt die App nicht aus.
if CommandLine.arguments.contains("--self-test") {
    let line = "/dev/disk4s1\tABCD1234\tArchiv SSD\tnative-ro\t/Volumes/Archiv SSD\textern\t100000\t-\ttrue\t-"
    let help = Engine.execute(["--help"])
    var appleError: NSDictionary?
    guard let drive=Drive(line), drive.permits("mount"), !drive.permits("test"), !drive.permits("probe"),
          let offline=Drive(line.replacingOccurrences(of:"native-ro", with:"offline")),
          offline.permits("probe"), help.text.contains("probe"), !offline.permits("transfer"),
          let writable=Drive(line.replacingOccurrences(of:"native-ro", with:"owned-rw")),
          writable.permits("transfer"), !writable.permits("importFiles"), help.text.contains("--file"),
          let previous=Drive(line.replacingOccurrences(of:"native-ro", with:"native-stale")),
          previous.permits("unmount"), previous.permits("importFiles"), previous.permits("access"),
          Job(action:"mount",drive:drive,backend:"fuse-t",files:[],finderCompat:true).mountOptions == ["--finder-compat"],
          Job(action:"mount",drive:drive,backend:"fuse-t",files:[],finderCompat:false).mountOptions.isEmpty,
          Job(action:"mount",drive:drive,backend:"macfuse",files:[],finderCompat:true).mountOptions.isEmpty,
          Job(action:"probe",drive:offline,backend:"fuse-t",files:[],finderCompat:true).mountOptions.isEmpty,
          drive.permits("importFiles"), drive.permits("access"), !writable.permits("access"),
          writable.arguments("copy").contains("--expect-session"),
          Engine.unique(drive,in:[writable]) != nil, Engine.unique(drive,in:[drive,writable]) == nil,
          let other=Drive(line.replacingOccurrences(of:"ABCD1234", with:"CAFE1234")),
          Engine.unique(drive,in:[other]) == nil, !drive.matches(other),
          let unnamed=Drive(line.replacingOccurrences(of:"ABCD1234", with:"-")),
          !unnamed.permits("importFiles"),
          drive.snapshot == "disk4s1|ABCD1234|-|100000|native-ro",
          Drive("unvollständig") == nil, help.code == 0, help.text.contains("--dry-run"),
          Assets.ui.contains("window.ntfsRender"), let script = NSAppleScript(source:Engine.authorization),
          script.compileAndReturnError(&appleError) else {
        let detail = appleError?.description ?? tr("CLI oder eingebettete App-Daten prüfen.", "Check the CLI or embedded app data.")
        print(tr("Selbsttest fehlgeschlagen. ", "Self-test failed. ") + detail)
        exit(1)
    }
    print(tr("Selbsttest bestanden. Keine Laufwerksänderung.", "Self-test passed. No drive changes."))
    exit(0)
}

let app=NSApplication.shared
let controller=Controller()
app.setActivationPolicy(.regular)
app.delegate=controller
app.run()
