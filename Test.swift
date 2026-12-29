import Foundation
@main struct Check {static func main(){signal(SIGPIPE,SIG_IGN);do{try testRun()}catch{print(error);exit(1)}}}
