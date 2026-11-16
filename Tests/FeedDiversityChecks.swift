import Foundation
struct Item: Equatable {let id:Int;let author:String;let score:Double;var fresh=false}
@main struct Checks {
    static func main() {
        let popular=(0...9).map{Item(id:$0,author:"popular",score:10-Double($0)/100)}
        let others=(10...15).map{Item(id:$0,author:"author\($0)",score:1)}
        let result=FeedDiversity.order(popular+others,author:{$0.author},score:{$0.score},discovery:{$0.fresh})
        precondition(result.count==16 && Set(result.map(\.id)).count==16)
        precondition(result.prefix(4).filter{$0.author=="popular"}.count==1)
        let discovery=(0...7).map{Item(id:$0,author:"a\($0)",score:10-Double($0))}+[Item(id:8,author:"new",score:-1,fresh:true)]
        precondition(FeedDiversity.order(discovery,author:{$0.author},score:{$0.score},discovery:{$0.fresh})[4].author=="new")
        print("Feed diversity checks passed")
    }
}
