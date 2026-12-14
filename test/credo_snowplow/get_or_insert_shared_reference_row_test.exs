defmodule CredoSnowplow.GetOrInsertSharedReferenceRowTest do
  use Credo.Test.Case

  alias CredoSnowplow.GetOrInsertSharedReferenceRow

  @my_app [catalog_schemas: [MyApp.Geo.Country, MyApp.Billing.Currency, MyApp.Accounts.Role]]
  @params [catalog_schemas: [Acme.Plans.Plan]]

  test "requires explicit reference schemas even when an example module name is used" do
    assert GetOrInsertSharedReferenceRow.param_defaults()[:catalog_schemas] == []

    "Repo.get_by(MyApp.Accounts.Role, key: key) || insert(:role, key: key)"
    |> to_source_file()
    |> run_check(GetOrInsertSharedReferenceRow)
    |> refute_issues()
  end

  test "reports a get-or-insert of a shared reference row by its full name" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "grants" do
                 role = Repo.get_by(MyApp.Accounts.Role, key: "admin") || insert(:role, key: "admin")
               end
             end
             """
             |> to_source_file()
             |> run_check(GetOrInsertSharedReferenceRow, @my_app)

    assert issue.check == GetOrInsertSharedReferenceRow
    assert issue.category == :warning
    assert issue.line_no == 5
    assert issue.message =~ "shared reference row"
    assert issue.message =~ "Repo.get_by!"
  end

  test "reports a get-or-build of an aliased reference schema with a variable key" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true
               alias MyApp.Accounts.Role

               defp user_role(key) do
                 build(:user_role, role: Repo.get_by(Role, key: key) || Factory.build(:role, key: key))
               end
             end
             """
             |> to_source_file()
             |> run_check(GetOrInsertSharedReferenceRow, @my_app)

    assert issue.check == GetOrInsertSharedReferenceRow
  end

  test "reports a reference schema named through a multi-alias" do
    assert [issue] =
             """
             defmodule SomeTest do
               alias MyApp.Accounts.{Role, UserRole}

               defp role!(key) do
                 MyApp.Repo.get_by(Role, key: key) ||
                   insert(:role, key: key, name: key)
               end
             end
             """
             |> to_source_file()
             |> run_check(GetOrInsertSharedReferenceRow, @my_app)

    assert issue.check == GetOrInsertSharedReferenceRow
  end

  test "reports a get-or-insert of a currency through Repo.insert!" do
    assert [issue] =
             """
             defmodule SomeTest do
               alias MyApp.Billing.Currency

               defp currency! do
                 Repo.get_by(Currency, code: "EUR") || Repo.insert!(%Currency{code: "EUR"})
               end
             end
             """
             |> to_source_file()
             |> run_check(GetOrInsertSharedReferenceRow, @my_app)

    assert issue.check == GetOrInsertSharedReferenceRow
  end

  test "reports a renamed alias" do
    assert [issue] =
             """
             defmodule SomeTest do
               alias MyApp.Accounts.Role, as: AccessRole

               defp role!(key) do
                 Repo.get_by(AccessRole, key: key) || insert(:role, key: key)
               end
             end
             """
             |> to_source_file()
             |> run_check(GetOrInsertSharedReferenceRow, @my_app)

    assert issue.check == GetOrInsertSharedReferenceRow
  end

  test "does not report Repo.get_by! of a seeded row" do
    """
    defmodule SomeTest do
      defp role!(key) do
        Repo.get_by!(MyApp.Accounts.Role, key: key)
      end
    end
    """
    |> to_source_file()
    |> run_check(GetOrInsertSharedReferenceRow, @my_app)
    |> refute_issues()
  end

  test "does not report a get-or-insert of a per-user row" do
    """
    defmodule SomeTest do
      alias MyApp.Accounts.UserRole

      defp user_role!(user, role) do
        Repo.get_by(UserRole, user_id: user.id, role_id: role.id) ||
          insert(:user_role, user: user, role: role)
      end
    end
    """
    |> to_source_file()
    |> run_check(GetOrInsertSharedReferenceRow, @my_app)
    |> refute_issues()
  end

  test "does not report a schema alias from another namespace" do
    """
    defmodule SomeTest do
      alias Other.Role

      defp role!(key) do
        Repo.get_by(Role, key: key) || insert(:other_role, key: key)
      end
    end
    """
    |> to_source_file()
    |> run_check(GetOrInsertSharedReferenceRow, @my_app)
    |> refute_issues()
  end

  test "does not report a fallback that does not write" do
    """
    defmodule SomeTest do
      defp role(key) do
        Repo.get_by(MyApp.Accounts.Role, key: key) || raise "missing \#{key}"
      end
    end
    """
    |> to_source_file()
    |> run_check(GetOrInsertSharedReferenceRow, @my_app)
    |> refute_issues()
  end

  describe "with configured reference schemas" do
    test "reports a get-or-insert of a configured schema" do
      assert [issue] =
               """
               defmodule SomeTest do
                 alias Acme.Plans.Plan

                 defp plan! do
                   Repo.get_by(Plan, name: "free") || insert(:plan, name: "free")
                 end
               end
               """
               |> to_source_file()
               |> run_check(GetOrInsertSharedReferenceRow, @params)

      assert issue.line_no == 5
    end

    test "does not report a MyApp reference schema" do
      """
      defmodule SomeTest do
        defp role!(key) do
          Repo.get_by(MyApp.Accounts.Role, key: key) || insert(:role, key: key)
        end
      end
      """
      |> to_source_file()
      |> run_check(GetOrInsertSharedReferenceRow, @params)
      |> refute_issues()
    end
  end
end
