defmodule CredoSnowplow.RefuteShortLiteralMatchTest do
  use Credo.Test.Case

  alias CredoSnowplow.RefuteShortLiteralMatch

  test "applies inclusive literal limits to each shape and counts only the digits in bounded regexes" do
    source = ~S"""
    test "renders" do
      refute render(view) =~ "Words"
      refute render(view) =~ "Longer"
      refute render(view) =~ "deadbeef"
      refute render(view) =~ "deadbeef0"
      refute render(element(view, "#row")) =~ ~r/\b123\b/
      refute render(element(view, "#row")) =~ "1234"
      refute inspect(data) =~ "1234-5678"
      refute inspect(data) =~ "1234-56789"
    end
    """

    issues =
      source
      |> to_source_file()
      |> run_check(RefuteShortLiteralMatch, max_word_length: 5, max_hex_length: 8, max_digits: 3, max_id_length: 9)

    assert Enum.map(issues, & &1.line_no) == [2, 4, 6, 8]
  end

  test "can narrow all overlapping patterns" do
    ~S"""
    test "renders" do
      refute render(view) =~ "123"
      refute inspect(data) =~ "123"
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch, max_word_length: 2, max_hex_length: 2, max_digits: 2, max_id_length: 2)
    |> refute_issues()
  end

  test "reports a short name refuted against a page bound from render_async" do
    assert [issue] =
             """
             defmodule PageTest do
               test "filters" do
                 {:ok, view, _html} = live(conn, "/users")
                 html = render_async(view)
                 refute html =~ "Bob"
               end
             end
             """
             |> to_source_file()
             |> run_check(RefuteShortLiteralMatch)

    assert issue.check == RefuteShortLiteralMatch
    assert issue.category == :warning
    assert issue.line_no == 5
    assert issue.message =~ "Bob"
  end

  test "reports the html bound from live/2" do
    """
    defmodule PageTest do
      test "hides" do
        {:ok, _view, html} = live(conn, "/plans")
        refute html =~ "Posts"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> refute_issues()

    """
    defmodule PageTest do
      test "hides" do
        {:ok, _view, html} = live(conn, "/plans")
        refute html =~ "Pos"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports a short number refuted against the html of render_click" do
    """
    defmodule PageTest do
      test "locked" do
        html =
          view
          |> element("button")
          |> render_click()

        refute html =~ "4321"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports a render_isolated_component page" do
    """
    defmodule ComponentTest do
      test "hides" do
        {:ok, _view, html} = render_isolated_component(Component, %{})
        refute html =~ "2027"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports a call used directly as the haystack" do
    """
    defmodule PageTest do
      test "hides" do
        refute render_async(view) =~ "48213"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports a piped response body" do
    """
    defmodule ControllerTest do
      test "hides" do
        refute conn |> get("/context") |> response(200) =~ "Ana"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports a variable bound from a piped response" do
    """
    defmodule ControllerTest do
      test "hides" do
        raw = conn |> get("/context") |> response(200)
        refute raw =~ "Ana"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports inspect, Jason.encode! and conn.resp_body" do
    """
    defmodule BlobTest do
      test "hides" do
        refute inspect(struct) =~ "abc"
        refute Jason.encode!(payload) =~ "123"
        refute conn.resp_body =~ "Bo"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issues(3)
  end

  test "reports String.contains? called directly and piped" do
    """
    defmodule PageTest do
      test "hides" do
        html = render(view)
        refute String.contains?(html, "Bob")
        refute html |> String.contains?("Bob")
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issues(2)
  end

  test "reports a short regex" do
    """
    defmodule PageTest do
      test "hides" do
        html = render(view)
        refute html =~ ~r/bob/i
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports a short number delimited by word boundaries on a page" do
    """
    defmodule PageTest do
      test "hides" do
        html = render_async(view)
        refute html =~ ~r/\\b2027\\b/
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports a short number delimited by word boundaries in an element-scoped render" do
    """
    defmodule PageTest do
      test "hides" do
        html = view |> element("#totals") |> render()
        refute html =~ ~r/\\b65000\\b/
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports a short number delimited by digit lookarounds on a page" do
    """
    defmodule PageTest do
      test "hides" do
        html = render_async(view)
        refute html =~ ~r/(?<!\\d)48213(?!\\d)/
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports a short number delimited by non-digit classes on a page" do
    """
    defmodule PageTest do
      test "hides" do
        html = render_async(view)
        refute html =~ ~r/[^0-9]48213\\D/
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "resolves a module attribute holding a short literal" do
    """
    defmodule PageTest do
      @code "48213"

      test "hides" do
        html = render(view)
        refute html =~ @code
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports a short number in an element-scoped render" do
    """
    defmodule PageTest do
      test "hides" do
        html = view |> element("#row") |> render()
        refute html =~ "2027"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports a four character token-safe word on a page" do
    """
    defmodule PageTest do
      test "hides" do
        {:ok, _view, html} = live(conn, "/dashboard")
        refute html =~ "Dave"
        refute html =~ "a_b-"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issues(2)
  end

  test "reports a hex literal of six characters or fewer on a page" do
    """
    defmodule PageTest do
      test "hides" do
        html = render(view)
        refute html =~ "65000"
        refute html =~ "c0ffee"
        refute html =~ "265050"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issues(3)
  end

  test "accepts five letter words and characters that no token holds" do
    """
    defmodule PageTest do
      test "hides" do
        html = render(view)
        refute html =~ "Alice"
        refute html =~ "C0FFEE1"
        refute html =~ "Cy:"
        refute html =~ "A-Z "
        refute html =~ "50%"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> refute_issues()
  end

  test "accepts text extracted with Floki or scrubbed with Regex.replace" do
    """
    defmodule PageTest do
      test "hides" do
        html = render(view)
        text = html |> Floki.parse_document!() |> Floki.text()
        refute text =~ "Eve"
        scrubbed = Regex.replace(~r/[0-9a-f-]{36}/, inspect(row), "")
        refute scrubbed =~ "735"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> refute_issues()
  end

  test "accepts short words in an element-scoped render" do
    """
    defmodule PageTest do
      test "copy" do
        html = view |> element("#message") |> render()
        refute html =~ "pay"
        refute render(element(view, "#guide")) =~ "task"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> refute_issues()
  end

  test "accepts long, delimited or non-literal values" do
    """
    defmodule PageTest do
      test "hides" do
        html = render_async(view)
        refute html =~ "Zxqvbn"
        refute html =~ "PIN 4321"
        refute html =~ ">Bob<"
        refute html =~ ~s("Ana")
        refute html =~ "1234567"
        refute html =~ "abcdefa"
        refute html =~ user.last_name
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> refute_issues()
  end

  test "accepts haystacks that are not a page or blob" do
    """
    defmodule CopyTest do
      test "copy" do
        body = Messages.welcome(user)
        refute body =~ "STOP"
        refute email.text_body =~ "Kim"
        refute log =~ "9999"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> refute_issues()
  end

  test "reports a digit or hex literal of up to 8 characters against inspect or JSON output" do
    """
    defmodule BlobTest do
      test "hides" do
        serialized = inspect(report)
        refute serialized =~ "555555"
        refute inspect(entry) =~ "1234567"
        refute inspect(forms) =~ "481-27"
        refute Jason.encode!(payload) =~ "deadbeef"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issues(4)
  end

  test "reports a digit literal against an email body" do
    """
    defmodule EmailTest do
      test "hides" do
        refute email.text_body =~ "52345"
        refute email.html_body =~ "52345"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issues(2)
  end

  test "reports a digit literal against a captured log" do
    """
    defmodule LogTest do
      test "hides" do
        log = capture_log(fn -> run() end)
        refute log =~ "9999"
        refute capture_log(fn -> run() end) =~ "abc"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issues(2)
  end

  test "reports a log from remote capture_log and from with_log" do
    """
    defmodule LogTest do
      test "hides" do
        log = ExUnit.CaptureLog.capture_log(fn -> run() end)
        refute log =~ "9999"
        {_result, logged} = with_log(fn -> run() end)
        refute logged =~ "abc"
        {:ok, remote} = ExUnit.CaptureLog.with_log(fn -> run() end)
        refute remote =~ "123"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issues(3)
  end

  test "does not report the result of with_log" do
    """
    defmodule LogTest do
      test "hides" do
        {result, _log} = with_log(fn -> run() end)
        refute result =~ "abc"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> refute_issues()
  end

  test "reports Kernel.inspect" do
    """
    defmodule BlobTest do
      test "hides" do
        refute Kernel.inspect(entry) =~ "52345"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports an email body bound by a map pattern" do
    """
    defmodule EmailTest do
      test "hides" do
        %{text_body: body} = email
        refute body =~ "9999"
        %Swoosh.Email{html_body: html} = email
        refute html =~ "abc"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issues(2)
  end

  test "reports a blob bound in a for generator" do
    """
    defmodule BlobTest do
      test "hides" do
        for inspected <- [inspect(check), inspect(changeset)] do
          refute inspected =~ "6789"
        end
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "reports a haystack passed to a local helper" do
    """
    defmodule LogTest do
      test "hides" do
        log = capture_log(fn -> run() end)
        refute_pii(log)
      end

      test "copy" do
        refute_pii(Messages.welcome(user))
      end

      defp refute_pii(log) do
        refute log =~ "452000"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issue()
  end

  test "does not report a helper only called with a plain value" do
    """
    defmodule CopyTest do
      test "copy" do
        refute_code(Messages.welcome(user))
      end

      defp refute_code(text) do
        refute text =~ "4521"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> refute_issues()
  end

  test "reports id-shaped literals against a raw response body" do
    """
    defmodule ApiTest do
      test "hides" do
        raw = conn |> get("/api/profile") |> response(200)
        refute raw =~ "5550206"
        refute conn.resp_body =~ "123456"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> assert_issues(2)
  end

  test "accepts long, delimited or non-hex literals against inspect, email and log output" do
    """
    defmodule BlobTest do
      test "hides" do
        log = capture_log(fn -> run() end)
        refute log =~ "alice@example.com"
        refute email.text_body =~ "Kim"
        refute email.html_body =~ "52,345"
        refute inspect(entry) =~ "123456789"
        refute inspect(entry) =~ "47-9912345"
        refute inspect(props) =~ "Zebra"
        refute inspect(props) =~ ~s("61842")
        refute inspect(props) =~ "+15555550123"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> refute_issues()
  end

  test "accepts an assert of a short literal" do
    """
    defmodule PageTest do
      test "shows" do
        html = render_async(view)
        assert html =~ "Bob"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> refute_issues()
  end

  test "does not carry a binding from one test into another" do
    """
    defmodule PageTest do
      test "renders" do
        html = render_async(view)
        assert html =~ "Bob"
      end

      test "copy" do
        html = Messages.welcome(user)
        refute html =~ "STOP"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch)
    |> refute_issues()
  end

  test "reports a page bound from a configured render_async helper" do
    """
    defmodule PageTest do
      test "filters" do
        html = render_async!(view)
        refute html =~ "Bob"
      end
    end
    """
    |> to_source_file()
    |> run_check(RefuteShortLiteralMatch, render_async_helper: :render_async!)
    |> assert_issue()
  end

  describe "with a configured render_async helper" do
    test "reports a page bound from the configured helper" do
      """
      defmodule PageTest do
        test "filters" do
          html = await_async!(view)
          refute html =~ "Bob"
        end
      end
      """
      |> to_source_file()
      |> run_check(RefuteShortLiteralMatch, render_async_helper: :await_async!)
      |> assert_issue()
    end

    test "ignores an unconfigured helper" do
      """
      defmodule PageTest do
        test "filters" do
          html = render_async!(view)
          refute html =~ "Bob"
        end
      end
      """
      |> to_source_file()
      |> run_check(RefuteShortLiteralMatch, render_async_helper: :await_async!)
      |> refute_issues()
    end
  end
end
