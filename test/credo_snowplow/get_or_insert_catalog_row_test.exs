defmodule CredoSnowplow.GetOrInsertCatalogRowTest do
  use Credo.Test.Case

  alias CredoSnowplow.GetOrInsertCatalogRow

  @my_app [catalog_schemas: [MyApp.Geo.Country, MyApp.Billing.Currency, MyApp.Accounts.Role]]
  @params [catalog_schemas: [Acme.Plans.Plan]]

  test "reports a get-or-insert of a catalog row by its full name" do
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
             |> run_check(GetOrInsertCatalogRow, @my_app)

    assert issue.check == GetOrInsertCatalogRow
    assert issue.category == :warning
    assert issue.line_no == 5
    assert issue.message =~ "Repo.get_by!"
  end

  test "reports a get-or-build of an aliased catalog schema with a variable key" do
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
             |> run_check(GetOrInsertCatalogRow, @my_app)

    assert issue.check == GetOrInsertCatalogRow
  end

  test "reports a catalog schema named through a multi-alias" do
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
             |> run_check(GetOrInsertCatalogRow, @my_app)

    assert issue.check == GetOrInsertCatalogRow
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
             |> run_check(GetOrInsertCatalogRow, @my_app)

    assert issue.check == GetOrInsertCatalogRow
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
             |> run_check(GetOrInsertCatalogRow, @my_app)

    assert issue.check == GetOrInsertCatalogRow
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
    |> run_check(GetOrInsertCatalogRow, @my_app)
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
    |> run_check(GetOrInsertCatalogRow, @my_app)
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
    |> run_check(GetOrInsertCatalogRow, @my_app)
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
    |> run_check(GetOrInsertCatalogRow, @my_app)
    |> refute_issues()
  end

  describe "with configured catalog schemas" do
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
               |> run_check(GetOrInsertCatalogRow, @params)

      assert issue.line_no == 5
    end

    test "does not report a MyApp catalog schema" do
      """
      defmodule SomeTest do
        defp role!(key) do
          Repo.get_by(MyApp.Accounts.Role, key: key) || insert(:role, key: key)
        end
      end
      """
      |> to_source_file()
      |> run_check(GetOrInsertCatalogRow, @params)
      |> refute_issues()
    end
  end
end
