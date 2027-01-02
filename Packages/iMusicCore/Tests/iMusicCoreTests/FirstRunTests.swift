import iMusicCore
import Testing

@Suite("First launch")
struct FirstRunTests {
    @Test("The chosen places are asked one after the other, then reading starts")
    func inOrder() {
        var run = FirstRun(chosen: [.files, .musicApp, .folder])
        #expect(run.start() == .ask(.musicApp))
        #expect(run.finished(.musicApp, added: true) == .ask(.folder))
        #expect(run.finished(.folder, added: true) == .ask(.files))
        #expect(run.finished(.files, added: true) == .read)
    }

    @Test("When everything is refused or closed, the person can choose again")
    func nothingAdded() {
        var run = FirstRun()
        #expect(run.start() == .ask(.musicApp))
        #expect(run.finished(.musicApp, added: false) == .ask(.folder))
        #expect(run.finished(.folder, added: false) == .choose)
        #expect(run.chosen == [.musicApp, .folder] && !run.hasMusic)
    }

    @Test("One place with music is enough")
    func oneAdded() {
        var run = FirstRun()
        _ = run.start()
        _ = run.finished(.musicApp, added: true)
        #expect(run.finished(.folder, added: false) == .read)
    }

    @Test("After a problem the places that gave music are not asked again")
    func problem() {
        var run = FirstRun()
        _ = run.start()
        _ = run.finished(.musicApp, added: true)
        #expect(run.stop() == .choose)
        #expect(run.chosen == [.folder] && run.hasMusic)
        #expect(run.start() == .ask(.folder))
    }

    @Test("Continue needs a choice, and music that is already there can be read")
    func empty() {
        var run = FirstRun(chosen: [])
        #expect(!run.canContinue && run.start() == .choose)
        run.chosen = [.files]
        #expect(run.canContinue && run.start() == .ask(.files))
    }
}
