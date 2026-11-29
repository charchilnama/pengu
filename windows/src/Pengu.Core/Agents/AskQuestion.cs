using System.Text.Json.Nodes;

namespace Pengu.Core;

// Port of Sources/Pengu/Agents/AskQuestion.swift (AskUserQuestion model, adapted from Coucou, MIT).

public sealed record AskQuestionOption(string Label, string Description);

public sealed record AskQuestionItem(
    /// <summary>Full question text.</summary>
    string Question,
    /// <summary>&lt;= 12 chars; section label.</summary>
    string Header,
    /// <summary>2-4 choices.</summary>
    IReadOnlyList<AskQuestionOption> Options,
    bool MultiSelect)
{
    /// <summary>True when at least one option carries a description (the card then lists options vertically).</summary>
    public bool HasDescriptions => Options.Any(o => o.Description.Length > 0);
}

public sealed record AskQuestion(IReadOnlyList<AskQuestionItem> Questions)
{
    /// <summary>Parses `tool_input` of an AskUserQuestion call. Null when malformed (caller falls back to the terminal).</summary>
    public static AskQuestion? Parse(JsonObject? toolInput)
    {
        if (AgentJson.ObjArray(toolInput?["questions"]) is not { } rawQs || rawQs.Count == 0 || rawQs.Count > 4) return null;
        var items = new List<AskQuestionItem>();
        foreach (var raw in rawQs)
        {
            if (AgentJson.Str(raw, "question") is not { Length: > 0 } question) return null;
            if (AgentJson.ObjArray(raw["options"]) is not { } rawOpts || rawOpts.Count < 2 || rawOpts.Count > 4) return null;
            var opts = new List<AskQuestionOption>();
            foreach (var opt in rawOpts)
            {
                if (AgentJson.Str(opt, "label") is not { Length: > 0 } label) return null;
                opts.Add(new AskQuestionOption(label, AgentJson.Str(opt, "description") ?? ""));
            }
            var header = AgentJson.PrefixChars(AgentJson.Str(raw, "header") ?? "", 12, out _);
            items.Add(new AskQuestionItem(question, header, opts, AgentJson.Bool(raw, "multiSelect") ?? false));
        }
        return new AskQuestion(items);
    }

    /// <summary>selections[i] = labels chosen for question i. Single-select -> string, multi-select -> List&lt;string&gt;;
    /// unanswered questions are omitted.</summary>
    public static Dictionary<string, object> BuildAnswers(IReadOnlyList<AskQuestionItem> questions, IReadOnlyList<IReadOnlyList<string>> selections)
    {
        var answers = new Dictionary<string, object>();
        for (int i = 0; i < questions.Count; i++)
        {
            if (i >= selections.Count || selections[i].Count == 0) continue;
            answers[questions[i].Question] = questions[i].MultiSelect ? selections[i].ToList() : selections[i][0];
        }
        return answers;
    }

    /// <summary>Transport form (IHookResponder.RespondQuestion): question text -> label(s) joined by ", ".</summary>
    public static Dictionary<string, string> Flatten(IReadOnlyDictionary<string, object> answers)
    {
        var o = new Dictionary<string, string>();
        foreach (var (q, v) in answers)
        {
            if (v is string s) o[q] = s;
            else if (v is IEnumerable<string> a) o[q] = string.Join(", ", a);
        }
        return o;
    }

    /// <summary>Convenience: selections -> transport answers.</summary>
    public static Dictionary<string, string> TransportAnswers(IReadOnlyList<AskQuestionItem> questions, IReadOnlyList<IReadOnlyList<string>> selections) =>
        Flatten(BuildAnswers(questions, selections));

    /// <summary>Contract model for the UI.</summary>
    public QuestionRequest Request(Guid id, string sessionId, DateTimeOffset receivedAt) =>
        new(id, sessionId, Questions.Select(q => new QuestionRequest.Question(
            q.Header.Length == 0 ? null : q.Header,
            q.Question,
            q.Options.Select(o => new QuestionRequest.Option(o.Label, o.Description.Length == 0 ? null : o.Description)).ToList(),
            q.MultiSelect)).ToList(), receivedAt);
}
