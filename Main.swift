import AppKit
import SwiftUI

final class AppDelegate:NSObject, NSApplicationDelegate, NSWindowDelegate{
    var window:NSWindow!
    var model=Studio()
    @objc func revealApplication(){
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }
    func applicationDidFinishLaunching(_ event:Notification){
        let menu=NSMenu(),appMenu=NSMenu()
        let item=NSMenuItem()
        menu.addItem(item);item.submenu=appMenu
        appMenu.addItem(withTitle:"About Gemini Cleaner",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        appMenu.addItem(withTitle:"Show Gemini Cleaner in Finder",action:#selector(revealApplication),keyEquivalent:"").target=self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:"Hide Gemini Cleaner",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        appMenu.addItem(withTitle:"Quit Gemini Cleaner",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit=NSMenu(title:"Edit"),e=NSMenuItem()
        menu.addItem(e);e.submenu=edit
        for (title,key) in [("Cut","x"),("Copy","c"),("Paste","v"),("Select All","a")]{
            edit.addItem(withTitle:title,action:NSSelectorFromString(title=="Select All" ? "selectAll:" : title.lowercased()+":"),keyEquivalent:key)
        }
        NSApp.mainMenu=menu
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:1090,height:768),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        model.host=window
        window.isReleasedWhenClosed=false;window.delegate=self
        window.title="Gemini Cleaner";window.appearance=NSAppearance(named:.darkAqua)
        let view=NSHostingView(rootView:StudioView(m:model))
        view.sizingOptions = [.minSize]
        window.contentView=view
        window.setContentSize(NSSize(width:1090,height:768))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        let files=CommandLine.arguments.dropFirst().filter{$0.hasPrefix("/")}.map{URL(fileURLWithPath:$0)}
        if !files.isEmpty,model.clip==nil{model.openFiles(files)}
    }
    func application(_ sender:NSApplication,open urls:[URL]){
        model.openFiles(urls)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
    func windowShouldClose(_ sender:NSWindow)->Bool{
        if model.render != nil{NSSound.beep();return false}
        return true
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply{
        if model.render != nil{ NSSound.beep();return .terminateCancel }
        return .terminateNow
    }
}
@main struct Program {
    static func main(){
        signal(SIGPIPE,SIG_IGN)
        if CommandLine.arguments.count>=5,CommandLine.arguments[1]=="--test"{
            do{try testRun()}catch{print(error);exit(1)}
            return
        }
        let app=NSApplication.shared
        let d=AppDelegate()
        app.setActivationPolicy(.regular)
        app.delegate=d
        withExtendedLifetime(d){app.run()}
    }
}
