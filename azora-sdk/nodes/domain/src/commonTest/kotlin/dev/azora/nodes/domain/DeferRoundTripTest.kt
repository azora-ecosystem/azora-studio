package dev.azora.nodes.domain

import org.azora.lang.frontend.Lexer
import org.azora.lang.frontend.Parser
import kotlin.test.Test
import kotlin.test.assertEquals

class DeferRoundTripTest {
    private fun render(source: String): String {
        val program = Parser(Lexer("func main() {\n$source\n}").tokenize()).parse()
        return AzSourcePrinter.printBlock(program.functions.single().body)
    }

    @Test fun singleStatementsDropBracesAndKeepTheNextStatementSeparate() {
        val expected = "defer state.flushing = false\nnext()"
        assertEquals(expected, render("defer { state.flushing = false }\nnext()"))
        assertEquals(expected, render(expected))
        assertEquals("error defer undo()", render("error defer undo()"))
        assertEquals("error defer undo()", render("fail defer { undo() }"))
    }

    @Test fun groupsAndRescueKeepTheirBlocks() {
        val group = "defer {\n    flush()\n    close()\n}"
        assertEquals(group, render(group))
        assertEquals("rescue {\n    recover()\n}", render("rescue { recover() }"))
    }
}
