import Foundation

public enum CommandExamples {
    public static var python: CustomCommand {
        CustomCommand(
            name: "py", type: .run, summary: tr("运行 Python，结果可以直接上屏", "Run Python; insert the result"),
            argv: ["python3", "-X", "utf8", "-c", pythonREPL], stdin: CustomCommand.placeholder, ascii: true,
            color: "blue")
    }

    public static let pythonREPL =
        "import sys;c=sys.path.pop(0) if sys.path[:1]==[''] else None;import ast;"
        + "c is None or sys.path.insert(0,c);t=ast.parse(sys.stdin.read(),'<input>');"
        + "e=t.body.pop() if t.body and isinstance(t.body[-1],ast.Expr) else None;g={'__name__':'__main__'};"
        + "exec(compile(t,'<input>','exec'),g);"
        + "v=None if e is None else eval(compile(ast.Expression(e.value),'<input>','eval'),g);"
        + "v is None or print(v if isinstance(v,str) else repr(v))"
}
