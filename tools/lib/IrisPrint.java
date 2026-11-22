import io.github.douira.glsl_transformer.ast.node.Version;
import io.github.douira.glsl_transformer.ast.node.external_declaration.FunctionDefinition;
import io.github.douira.glsl_transformer.ast.print.PrintType;
import io.github.douira.glsl_transformer.ast.query.RootSupplier;
import io.github.douira.glsl_transformer.ast.transform.SingleASTTransformer;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

// Iris の TransformPatcher と同じ glsl-transformer で解析し直して印字する (浮動小数の f の付け足しと、CompatibilityTransformer の未使用関数の削除を再現)
// NVIDIA のコンパイラの最適化の打ち切りは本文の大きさで決まり、この印字だけで越えるかが変わるので、ゲームと同じ形の本文で調べるために使う
// 引数: 1 行に「入力<TAB>出力」の一覧のファイル。JVM の起動が重いので 1 回でまとめて印字する
public class IrisPrint {
    public static void main(String[] args) throws Exception {
        Pattern versionRe = Pattern.compile("#version\\s+(\\d+)");
        for (String line : Files.readAllLines(Path.of(args[0]))) {
            if (line.isBlank()) continue;
            String[] io = line.split("\t");
            String src = Files.readString(Path.of(io[0]));
            SingleASTTransformer<?> t = new SingleASTTransformer<>();
            t.setRootSupplier(RootSupplier.PREFIX_UNORDERED_ED_EXACT);
            t.setPrintType(PrintType.SIMPLE);
            Matcher m = versionRe.matcher(src);
            if (m.find()) t.getLexer().version = Version.fromNumber(Integer.parseInt(m.group(1)));
            t.setTransformation((tree, root) -> {
                tree.outputOptions.enablePrintInfo();
                root.indexBuildSession(() -> {
                    List<FunctionDefinition> unused = new ArrayList<>();
                    for (FunctionDefinition d : root.nodeIndex.get(FunctionDefinition.class)) {
                        String name = d.getFunctionPrototype().getName().getName();
                        if (!name.equals("main") && root.identifierIndex.getStream(name).count() <= 1) unused.add(d);
                    }
                    for (FunctionDefinition d : unused) d.detachAndDelete();
                });
            });
            Files.writeString(Path.of(io[1]), t.transform(src));
        }
    }
}
