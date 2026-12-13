defmodule CredoSnowplow.ObanUniqueConflictWithoutPinnedTimeTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.ObanUniqueConflictWithoutPinnedTime

  @params [clock_mock: Acme.Time.Fake]

  test "it should report a conflict assertion in a test that does not pin the time" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "dedupes" do
                 assert {:ok, _} = Oban.insert(Worker.new(%{}))
                 assert {:ok, %Oban.Job{conflict?: true}} = Oban.insert(Worker.new(%{}))
               end
             end
             """
             |> to_source_file()
             |> run_check(ObanUniqueConflictWithoutPinnedTime)

    assert issue.check == ObanUniqueConflictWithoutPinnedTime
    assert issue.category == :warning
    assert issue.line_no == 6

    assert issue.message ==
             "This Oban conflict assertion uses the wall clock for the unique bucket. " <>
               "Pin :inserted_at on the job or freeze MyApp.Clock.Mox utc_now."
  end

  test "it should report a plain conflict match without assert" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "dedupes" do
                 {:ok, %{conflict?: true}} = Oban.insert(Worker.new(%{}))
               end
             end
             """
             |> to_source_file()
             |> run_check(ObanUniqueConflictWithoutPinnedTime)

    assert issue.check == ObanUniqueConflictWithoutPinnedTime
  end

  test "it should report an assert on the conflict? field" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "dedupes" do
                 {:ok, dup} = Oban.insert(Worker.new(%{}))
                 assert dup.conflict?
               end
             end
             """
             |> to_source_file()
             |> run_check(ObanUniqueConflictWithoutPinnedTime)

    assert issue.check == ObanUniqueConflictWithoutPinnedTime
    assert issue.line_no == 6
  end

  test "it should report an assert that the conflict? field equals true" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "dedupes" do
                 {:ok, dup} = Oban.insert(Worker.new(%{}))
                 assert dup.conflict? == true
               end
             end
             """
             |> to_source_file()
             |> run_check(ObanUniqueConflictWithoutPinnedTime)

    assert issue.check == ObanUniqueConflictWithoutPinnedTime
    assert issue.line_no == 6
  end

  test "it should NOT report a refute on the conflict? field" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "inserts" do
        {:ok, job} = Oban.insert(Worker.new(%{}))
        refute job.conflict?
      end
    end
    """
    |> to_source_file()
    |> run_check(ObanUniqueConflictWithoutPinnedTime)
    |> refute_issues()
  end

  test "it should NOT report an assert on the conflict? field when the test pins inserted_at" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "dedupes" do
        job = Ecto.Changeset.put_change(Worker.new(%{}), :inserted_at, @at)
        {:ok, dup} = Oban.insert(job)
        assert dup.conflict?
      end
    end
    """
    |> to_source_file()
    |> run_check(ObanUniqueConflictWithoutPinnedTime)
    |> refute_issues()
  end

  test "it should report a conflict assertion when only another test pins the time" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "different buckets" do
                 Worker.new(%{})
                 |> Ecto.Changeset.put_change(:inserted_at, ~U[2026-01-01 00:00:00.000000Z])
                 |> Oban.insert()
               end

               test "dedupes" do
                 assert {:ok, _} = Oban.insert(Worker.new(%{}))

                 assert {:ok, %Oban.Job{conflict?: true}} = Oban.insert(Worker.new(%{}))
               end
             end
             """
             |> to_source_file()
             |> run_check(ObanUniqueConflictWithoutPinnedTime)

    assert issue.line_no == 13
  end

  test "it should NOT report a test that pins inserted_at with put_change" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "dedupes" do
        at = ~U[2026-01-01 00:00:59.999000Z]
        job = Ecto.Changeset.put_change(Worker.new(%{}), :inserted_at, at)
        assert {:ok, _} = Oban.insert(job)
        assert {:ok, %Oban.Job{conflict?: true}} = Oban.insert(job)
      end
    end
    """
    |> to_source_file()
    |> run_check(ObanUniqueConflictWithoutPinnedTime)
    |> refute_issues()
  end

  test "it should NOT report a test that pins inserted_at with force_change" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "dedupes" do
        job = %{} |> Worker.new() |> force_change(:inserted_at, @at)
        assert {:ok, %Oban.Job{conflict?: true}} = Oban.insert(job)
      end
    end
    """
    |> to_source_file()
    |> run_check(ObanUniqueConflictWithoutPinnedTime)
    |> refute_issues()
  end

  test "it should NOT report a test that freezes the clock mock" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "dedupes" do
        stub(MyApp.Clock.Mox, :utc_now, fn -> @at end)
        assert {:ok, _} = Context.enqueue()
        assert {:ok, %Oban.Job{conflict?: true}} = Context.enqueue()
      end
    end
    """
    |> to_source_file()
    |> run_check(ObanUniqueConflictWithoutPinnedTime)
    |> refute_issues()
  end

  test "it should NOT report a test whose setup freezes the clock" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      setup do
        Mox.stub(Clock.Mox, :utc_now, fn -> @at end)
        :ok
      end

      test "dedupes" do
        assert {:ok, %Oban.Job{conflict?: true}} = Context.enqueue()
      end
    end
    """
    |> to_source_file()
    |> run_check(ObanUniqueConflictWithoutPinnedTime)
    |> refute_issues()
  end

  test "it should NOT report a test that pins through a helper" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "dedupes" do
        assert {:ok, _} = insert_job(1)
        assert {:ok, %{conflict?: true}} = insert_job(1)
      end

      defp insert_job(n) do
        n |> job() |> Oban.insert()
      end

      defp job(n) do
        %{n: n}
        |> Worker.new()
        |> Ecto.Changeset.put_change(:inserted_at, @at)
      end
    end
    """
    |> to_source_file()
    |> run_check(ObanUniqueConflictWithoutPinnedTime)
    |> refute_issues()
  end

  test "it should NOT report a conflicted job built as a stubbed return value" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "shows the queued state" do
        with_mock Enqueuer, enqueue: fn _id -> {:ok, %Oban.Job{conflict?: true}} end do
          assert render_click(view) =~ "already queued"
        end
      end
    end
    """
    |> to_source_file()
    |> run_check(ObanUniqueConflictWithoutPinnedTime)
    |> refute_issues()
  end

  test "it should NOT report a test that asserts no conflict" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "inserts" do
        assert {:ok, %Oban.Job{conflict?: false}} = Oban.insert(Worker.new(%{}))
      end
    end
    """
    |> to_source_file()
    |> run_check(ObanUniqueConflictWithoutPinnedTime)
    |> refute_issues()
  end

  describe "with a configured clock mock" do
    test "it should NOT report a test that freezes the configured mock" do
      """
      defmodule SomeTest do
        test "dedupes" do
          stub(Acme.Time.Fake, :utc_now, fn -> @at end)
          assert {:ok, %Oban.Job{conflict?: true}} = Context.enqueue()
        end
      end
      """
      |> to_source_file()
      |> run_check(ObanUniqueConflictWithoutPinnedTime, @params)
      |> refute_issues()
    end

    test "it should report a test that freezes only the default mock" do
      assert [issue] =
               """
               defmodule SomeTest do
                 test "dedupes" do
                   stub(MyApp.Clock.Mox, :utc_now, fn -> @at end)
                   assert {:ok, %Oban.Job{conflict?: true}} = Context.enqueue()
                 end
               end
               """
               |> to_source_file()
               |> run_check(ObanUniqueConflictWithoutPinnedTime, @params)

      assert issue.line_no == 4
    end

    test "it should name the configured mock in the message" do
      assert [issue] =
               """
               defmodule SomeTest do
                 test "dedupes" do
                   assert {:ok, %Oban.Job{conflict?: true}} = Context.enqueue()
                 end
               end
               """
               |> to_source_file()
               |> run_check(ObanUniqueConflictWithoutPinnedTime, @params)

      assert issue.message ==
               "This Oban conflict assertion uses the wall clock for the unique bucket. " <>
                 "Pin :inserted_at on the job or freeze Acme.Time.Fake utc_now."
    end

    test "it should NOT report a test that freezes a configured mock written as its bare alias" do
      """
      defmodule SomeTest do
        alias MyApp.ClockMock

        test "dedupes" do
          Mox.stub(ClockMock, :utc_now, fn -> @at end)
          assert {:ok, %Oban.Job{conflict?: true}} = Context.enqueue()
        end
      end
      """
      |> to_source_file()
      |> run_check(ObanUniqueConflictWithoutPinnedTime, clock_mock: MyApp.ClockMock)
      |> refute_issues()
    end
  end
end
