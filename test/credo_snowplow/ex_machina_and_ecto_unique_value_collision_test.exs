defmodule CredoSnowplow.ExMachinaAndEctoUniqueValueCollisionTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.ExMachinaAndEctoUniqueValueCollision

  @scoped [
    unique_fields: %{"store" => [:code], "warehouse" => [:code]},
    scoped_unique_fields: %{{"warehouse", :code} => {:location, :country, "US"}}
  ]

  @stores [
    unique_fields: %{"store" => [:code]},
    scoped_unique_fields: %{{"store", :code} => {:address, :country, "FR"}}
  ]

  @users [
    owner_tables: %{"user" => "users", "account" => "accounts"},
    unique_fields: %{"users" => [:email, :username], "accounts" => [:email]}
  ]
  @admin_users [owner_tables: %{"user" => "users", "admin_user" => "users"}, unique_fields: @users[:unique_fields]]

  test "does not infer tables or unique fields from user and account factories" do
    source =
      async_file("""
      insert(:user, email: "user@example.com", username: "member")
      insert(:account, email: "account@example.com", subdomain: "shop")
      """)

    files = [{"test/a_test.exs", source}, {"test/b_test.exs", source}]
    refute_issues(run_on(files, unique_fields: %{"users" => [:email]}))
  end

  test "reports a user email literal inserted by two async files" do
    issues =
      run_on_users([
        {"test/a_test.exs", async_file("insert(:user, email: \"alice@example.com\")")},
        {"test/b_test.exs", async_file("insert(:user, email: \"alice@example.com\")")}
      ])

    assert [first, second] = Enum.sort_by(issues, & &1.filename)
    assert first.check == ExMachinaAndEctoUniqueValueCollision
    assert first.filename == "test/a_test.exs"
    assert first.line_no == 5
    assert second.check == ExMachinaAndEctoUniqueValueCollision
    assert second.filename == "test/b_test.exs"
    assert first.message =~ "alice@example.com"
    assert first.message =~ "test/b_test.exs"
  end

  test "matches insert_all map and keyword rows by destination and configured unique field" do
    issues =
      run_on_users([
        {"test/a_test.exs", async_file(~s|Repo.insert_all(MyApp.User, [%{email: "a"}, %{email: "shared"}])|)},
        {"test/b_test.exs", async_file(~s/"users" |> Repo.insert_all([[email: "shared"]], returning: true)/)}
      ])

    assert [_, _] = issues
    assert Enum.all?(issues, &(&1.trigger == "shared" and &1.line_no == 5))
  end

  test "matches bulk inserts against ordinary inserts, using an explicit source over the schema" do
    issues =
      run_on_users([
        {"test/a_test.exs", async_file(~s|Repo.insert_all({"users", Person}, [%{email: "shared"}])|)},
        {"test/b_test.exs", async_file(~s|insert(:user, email: "shared")|)}
      ])

    assert [_, _] = issues
  end

  test "matches integer IDs in bulk and ordinary inserts with an explicit id field" do
    assert [_, _] =
             run_on(
               [
                 {"test/a_test.exs", async_file("Repo.insert_all(MyApp.User, [[id: -5]])")},
                 {"test/b_test.exs", async_file("Repo.insert!(%User{id: -5})")}
               ],
               unique_fields: %{"user" => [:id]}
             )
  end

  test "ignores unrelated tables, unconfigured fields, query sources and dynamic destinations" do
    refute_issues(
      run_on_users([
        {"test/a_test.exs", async_file(~s|Repo.insert_all(User, [%{email: "shared", name: "Joe"}])|)},
        {"test/b_test.exs",
         async_file("""
         Repo.insert_all(Account, [%{email: "shared"}])
         Repo.insert_all(User, [[name: "Joe"]])
         Repo.insert_all(User, from(u in User, select: %{email: "shared"}))
         Repo.insert_all(destination, [%{email: "shared"}])
         """)}
      ])
    )
  end

  test "names both conflicting modules and lines in the same file" do
    source = """
    defmodule CreateTest do
      use MyApp.DataCase, async: true
      test "creates", do: insert(:user, email: "alice@example.com")
    end

    defmodule UpdateTest do
      use MyApp.DataCase, async: true
      test "updates", do: Repo.insert_all(User, [%{email: "alice@example.com"}])
    end
    """

    issues = run_on([{"test/users_test.exs", source}], unique_fields: %{"user" => [:email]})
    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 3
    assert first.message =~ "UpdateTest"
    assert first.message =~ "test/users_test.exs:8"
    assert second.line_no == 8
    assert second.message =~ "CreateTest"
    assert second.message =~ "test/users_test.exs:3"
  end

  test "resolves attributes separately and excludes nested sync modules" do
    source = """
    defmodule CreateTest do
      use MyApp.DataCase, async: true
      @name "alice"
      test "creates", do: insert(:user, username: @name)

      defmodule SerialTest do
        use MyApp.DataCase
        test "updates", do: insert(:user, username: "alice")
      end
    end

    defmodule UpdateTest do
      use MyApp.DataCase, async: true
      @name "bob"
      test "updates", do: insert(:user, username: @name)
    end
    """

    refute_issues(run_on_users([{"test/users_test.exs", source}]))
  end

  test "skips peers in the same group while reporting other groups" do
    first = async_file("insert(:user, id: -1)") |> String.replace("async: true", "async: true, group: :users")
    second = String.replace(first, "SomeTest", "SecondTest")
    third = String.replace(first, ":users", ":accounts")
    files = [{"test/a.exs", first}, {"test/b.exs", second}]
    refute_issues(run_on(files, unique_fields: %{"user" => [:id]}))

    issues = run_on([{"test/c.exs", third} | files], unique_fields: %{"user" => [:id]})
    assert [a, b, c] = Enum.sort_by(issues, & &1.filename)
    refute a.message =~ "test/b.exs"
    refute b.message =~ "test/a.exs"
    assert c.message =~ "test/a.exs"
    assert c.message =~ "test/b.exs"
  end

  test "reports a single literal once for concurrent parameter sets" do
    source = """
    defmodule LocalesTest do
      use MyApp.DataCase, async: true, parameterize: [%{lang: :en}, %{lang: :fr}, %{lang: :de}]
      test "localized", %{lang: lang} do
        insert(:user, email: "alice@example.com", lang: lang)
      end
    end
    """

    assert [issue] = run_on_users([{"test/locales_test.exs", source}])
    assert issue.line_no == 4
    assert issue.message =~ "parameter sets"
    assert issue.message =~ "LocalesTest"
  end

  test "ignores serialized, single and unknown parameter sets" do
    for opts <- [
          "async: false, parameterize: [%{}, %{}]",
          "async: true, group: :users, parameterize: [%{}, %{}]",
          "async: true, parameterize: [%{}]",
          "async: true, parameterize: @params"
        ] do
      source = async_file("insert(:user, id: -1)") |> String.replace("async: true", opts)
      refute_issues(run_on([{"test/users_test.exs", source}], unique_fields: %{"user" => [:id]}))
    end
  end

  test "does not treat parameter definitions as repeated inserts" do
    source = """
    defmodule UsersTest do
      use MyApp.DataCase, async: true, parameterize: [%{login: "alice"}, %{login: "bob"}]
      test "logs in", %{login: login}, do: insert(:user, login: login)
    end
    """

    refute_issues(run_on([{"test/users_test.exs", source}], param_map_fields: ["login"]))
  end

  test "does not report the same literal used twice inside one ordinary module" do
    refute_issues(
      run_on_users([
        {"test/a_test.exs",
         async_file("""
         insert(:user, email: "alice@example.com")
         insert(:user, email: "alice@example.com")
         """)},
        {"test/b_test.exs", async_file("insert(:user, email: \"other@example.com\")")}
      ])
    )
  end

  test "does not report when the other file is sync" do
    refute_issues(
      run_on_users([
        {"test/a_test.exs", async_file("insert(:user, email: \"alice@example.com\")")},
        {"test/b_test.exs", sync_file("insert(:user, email: \"alice@example.com\")")}
      ])
    )
  end

  test "does not report an email on a factory without a unique email index" do
    refute_issues(
      run_on_users([
        {"test/a_test.exs", async_file("insert(:post, email: \"alice@example.com\")")},
        {"test/b_test.exs", async_file("insert(:post, email: \"alice@example.com\")")}
      ])
    )
  end

  test "does not report the same value on different factories" do
    refute_issues(
      run_on_users([
        {"test/a_test.exs", async_file("insert(:user, email: \"alice@example.com\")")},
        {"test/b_test.exs", async_file("insert(:account, email: \"alice@example.com\")")}
      ])
    )
  end

  test "does not report interpolated values" do
    refute_issues(
      run_on_users([
        {"test/a_test.exs", async_file("insert(:user, email: \"alice-\#{n}@example.com\")")},
        {"test/b_test.exs", async_file("insert(:user, email: \"alice-\#{n}@example.com\")")}
      ])
    )
  end

  test "reports a nested account build inside a membership insert" do
    nested = "insert(:membership, account: build(:account, email: \"admin@example.com\"))"

    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file(nested)},
               {"test/b_test.exs", async_file(nested)}
             ])
  end

  test "reports a username literal across files" do
    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file("insert(:user, username: \"alice\")")},
               {"test/b_test.exs", async_file("insert(:user, %{username: \"alice\"})")}
             ])
  end

  test "resolves module attribute literals" do
    attribute_file = """
    defmodule AttrTest do
      use ExUnit.Case, async: true

      @username "alice-1"

      test "x" do
        insert(:user, username: @username)
      end
    end
    """

    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", attribute_file},
               {"test/b_test.exs", async_file("insert(:user, username: \"alice-1\")")}
             ])
  end

  test "reports external ids in atom and string keyed param maps" do
    assert [_first, _second] =
             run_on(
               [
                 {"test/a_test.exs", async_file("Customers.create(%{external_id: \"ext-1234\"})")},
                 {"test/b_test.exs", async_file(~s[perform(%{"external_id" => "ext-1234"})])}
               ],
               param_map_fields: ["external_id"]
             )
  end

  test "does not report a param map key by default" do
    refute_issues(
      run_on(
        [
          {"test/a_test.exs", async_file("Customers.create(%{external_id: \"ext-1234\"})")},
          {"test/b_test.exs", async_file(~s[perform(%{"external_id" => "ext-1234"})])}
        ],
        @users
      )
    )
  end

  test "reports a factory external id across files" do
    assert [_first, _second] =
             run_on(
               [
                 {"test/a_test.exs", async_file("insert(:invoice, external_id: \"ext-123456\")")},
                 {"test/b_test.exs", async_file("insert(:invoice, external_id: \"ext-123456\")")}
               ],
               unique_fields: %{"invoice" => [:external_id]}
             )
  end

  test "reports an order reference across files" do
    assert [_first, _second] =
             run_on(
               [
                 {"test/a_test.exs", async_file("insert(:order, reference: \"1003\")")},
                 {"test/b_test.exs", async_file("insert(:order, reference: \"1003\")")}
               ],
               unique_fields: %{"order" => [:reference]}
             )
  end

  test "reports a UUID id literal across files" do
    uuid_insert = "insert(:team, id: \"00000000-0000-0000-0000-000000000003\")"

    assert [_first, _second] =
             run_on(
               [
                 {"test/a_test.exs", async_file(uuid_insert)},
                 {"test/b_test.exs", async_file(uuid_insert)}
               ],
               unique_fields: %{"team" => [:id]}
             )
  end

  test "reports a negative integer id inserted by two async files" do
    assert [_first, _second] =
             run_on(
               [
                 {"test/a_test.exs", async_file("insert(:post, id: -1)")},
                 {"test/b_test.exs", async_file("insert(:post, id: -1)")}
               ],
               unique_fields: %{"post" => [:id]}
             )
  end

  test "reports a negative integer id in a struct passed to Repo.insert" do
    assert [_first, _second] =
             run_on(
               [
                 {"test/a_test.exs", async_file("Repo.insert!(%MyApp.Post{id: -7})")},
                 {"test/b_test.exs", async_file("insert(:post, id: -7)")}
               ],
               unique_fields: %{"post" => [:id]}
             )
  end

  test "does not report different negative integer ids across files" do
    refute_issues(
      run_on(
        [
          {"test/a_test.exs", async_file("insert(:post, id: -1)")},
          {"test/b_test.exs", async_file("insert(:post, id: -2)")}
        ],
        unique_fields: %{"post" => [:id]}
      )
    )
  end

  test "reports a struct literal passed to Repo.insert" do
    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file("Repo.insert!(%MyApp.User{email: \"x@example.com\"})")},
               {"test/b_test.exs", async_file("insert(:user, email: \"x@example.com\")")}
             ])
  end

  test "does not report an in-memory struct that is never inserted" do
    refute_issues(
      run_on_users([
        {"test/a_test.exs", async_file("user = %MyApp.User{username: \"abc123\"}")},
        {"test/b_test.exs", async_file("insert(:user, username: \"abc123\")")}
      ])
    )
  end

  test "does not report a build that is never inserted" do
    refute_issues(
      run_on_users([
        {"test/a_test.exs", async_file("build(:user, email: \"alice@example.com\")")},
        {"test/b_test.exs", async_file("build(:user, email: \"alice@example.com\")")}
      ])
    )
  end

  test "does not report a build_list that is never inserted" do
    refute_issues(
      run_on_users([
        {"test/a_test.exs", async_file("build_list(2, :user, email: \"alice@example.com\")")},
        {"test/b_test.exs", async_file("insert(:user, email: \"alice@example.com\")")}
      ])
    )
  end

  test "reports params_for passed to a create function" do
    create = "{:ok, _} = Accounts.create_user(params_for(:user, email: \"alice@example.com\"))"

    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file(create)},
               {"test/b_test.exs", async_file(create)}
             ])
  end

  test "reports params_for posted to a controller" do
    request = "post(conn, \"/users\", user: params_for(:user, email: \"alice@example.com\"))"

    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file(request)},
               {"test/b_test.exs", async_file(request)}
             ])
  end

  test "reports string_params_for submitted through a form" do
    submit =
      "view |> form(\"#f\", user: string_params_for(:user, email: \"alice@example.com\")) |> render_submit()"

    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file(submit)},
               {"test/b_test.exs", async_file(submit)}
             ])
  end

  test "reports a build bound to a variable and inserted later in the same body" do
    inserted = "user = build(:user, email: \"alice@example.com\")\nRepo.insert!(user)"

    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file(inserted)},
               {"test/b_test.exs", async_file(inserted)}
             ])
  end

  test "reports a build bound to a variable and piped into insert later in the same body" do
    inserted = "user = build(:user, email: \"alice@example.com\")\nuser |> Repo.insert!()"

    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file(inserted)},
               {"test/b_test.exs", async_file(inserted)}
             ])
  end

  test "does not report a build bound to a variable that is never inserted" do
    refute_issues(
      run_on_users([
        {"test/a_test.exs", async_file("user = build(:user, email: \"alice@example.com\")\nrender(user)")},
        {"test/b_test.exs", async_file("user = build(:user, email: \"alice@example.com\")\nrender(user)")}
      ])
    )
  end

  test "does not report a build bound to a variable that is only read in an assertion" do
    read = "user = build(:user, email: \"alice@example.com\")\nassert user.email == \"alice@example.com\""

    refute_issues(
      run_on_users([
        {"test/a_test.exs", async_file(read)},
        {"test/b_test.exs", async_file(read)}
      ])
    )
  end

  test "reports a build piped through a helper, bound to a variable and inserted later" do
    inserted = "user = build(:user, email: \"alice@example.com\") |> with_avatar()\ninsert(user)"

    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file(inserted)},
               {"test/b_test.exs", async_file(inserted)}
             ])
  end

  test "reports a build bound to a variable used inside a larger insert argument" do
    inserted = "user = build(:user, email: \"alice@example.com\")\nRepo.insert!(%{user | name: \"x\"})"

    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file(inserted)},
               {"test/b_test.exs", async_file(inserted)}
             ])
  end

  test "reports a build in a list bound to a variable and inserted through a captured insert" do
    inserted = "users = [build(:user, email: \"alice@example.com\")]\nEnum.each(users, &Repo.insert!/1)"

    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file(inserted)},
               {"test/b_test.exs", async_file(inserted)}
             ])
  end

  test "reports a build piped into Repo.insert!" do
    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file(":user |> build(email: \"alice@example.com\") |> Repo.insert!()")},
               {"test/b_test.exs", async_file("insert(:user, email: \"alice@example.com\")")}
             ])
  end

  test "reports a struct passed to Repo.insert_or_update" do
    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file("Repo.insert_or_update(%MyApp.User{email: \"alice@example.com\"})")},
               {"test/b_test.exs", async_file("insert(:user, email: \"alice@example.com\")")}
             ])
  end

  test "reports a build passed to Repo.insert" do
    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file("Repo.insert(build(:user, email: \"alice@example.com\"))")},
               {"test/b_test.exs", async_file("insert(:user, email: \"alice@example.com\")")}
             ])
  end

  test "reports a factory piped into insert" do
    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file(":user |> insert(email: \"alice@example.com\")")},
               {"test/b_test.exs", async_file("insert(:user, email: \"alice@example.com\")")}
             ])
  end

  test "reports a struct piped into Repo.insert!" do
    assert [_first, _second] =
             run_on_users([
               {"test/a_test.exs", async_file("%MyApp.User{email: \"alice@example.com\"} |> Repo.insert!()")},
               {"test/b_test.exs", async_file("insert(:user, email: \"alice@example.com\")")}
             ])
  end

  test "reports an admin user email literal across files" do
    assert [_first, _second] =
             run_on(
               [
                 {"test/a_test.exs", async_file("insert(:admin_user, email: \"shared@example.com\")")},
                 {"test/b_test.exs", async_file("insert(:admin_user, email: \"shared@example.com\")")}
               ],
               @admin_users
             )
  end

  test "reports an admin user and a user sharing a username on the users table" do
    assert [_first, _second] =
             run_on(
               [
                 {"test/a_test.exs", async_file("insert(:admin_user, username: \"alice\")")},
                 {"test/b_test.exs", async_file("insert(:user, username: \"alice\")")}
               ],
               @admin_users
             )
  end

  test "does not map an admin user to the users table by default" do
    refute_issues(
      run_on_users([
        {"test/a_test.exs", async_file("insert(:admin_user, username: \"alice\")")},
        {"test/b_test.exs", async_file("insert(:user, username: \"alice\")")}
      ])
    )
  end

  test "reports an admin user struct and a user factory sharing an email" do
    assert [_first, _second] =
             run_on(
               [
                 {"test/a_test.exs",
                  async_file("Repo.insert!(%MyApp.Accounts.AdminUser{email: \"shared@example.com\"})")},
                 {"test/b_test.exs", async_file("insert(:user, email: \"shared@example.com\")")}
               ],
               @admin_users
             )
  end

  test "reports a string account id across files" do
    assert [_first, _second] =
             run_on(
               [
                 {"test/a_test.exs", async_file("insert(:account, id: \"acct-1\")")},
                 {"test/b_test.exs", async_file("insert(:account, id: \"acct-1\")")}
               ],
               unique_fields: %{"account" => [:id]}
             )
  end

  test "id values count only when the owner lists id as unique" do
    for value <- [5, -5, "acct-1", "abcdefghijklmnop", "00000000-0000-0000-0000-000000000003"] do
      source = async_file("insert(:account, id: #{inspect(value)})")
      files = [{"test/a.exs", source}, {"test/b.exs", source}]
      refute_issues(run_on(files, unique_fields: %{"account" => [:code]}))
      assert [_, _] = run_on(files, unique_fields: %{"account" => [:id]})
    end
  end

  test "keeps integer and string literals distinct within a scope" do
    files = [
      {"test/a.exs", async_file("insert(:store, code: 123)")},
      {"test/b.exs", async_file(~s[insert(:store, code: "123")])}
    ]

    refute_issues(run_on(files, @stores))
  end

  test "reports a store code in the same country across files" do
    store = ~s[insert(:store, code: "S-1", address: build(:address, country: "PT"))]

    assert [_first, _second] =
             run_on(
               [
                 {"test/a_test.exs", async_file(store)},
                 {"test/b_test.exs", async_file(store)}
               ],
               @stores
             )
  end

  test "does not report a store code by default" do
    store = ~s[insert(:store, code: "S-1", address: build(:address, country: "PT"))]

    refute_issues(
      run_on(
        [
          {"test/a_test.exs", async_file(store)},
          {"test/b_test.exs", async_file(store)}
        ],
        @users
      )
    )
  end

  test "reports a store code on the factory default country" do
    assert [_first, _second] =
             run_on(
               [
                 {"test/a_test.exs", async_file("insert(:store, code: \"S-1\")")},
                 {"test/b_test.exs",
                  async_file(~s[insert(:store, code: "S-1", address: build(:address, country: "FR"))])}
               ],
               @stores
             )
  end

  test "does not report a store code in different countries" do
    refute_issues(
      run_on(
        [
          {"test/a_test.exs", async_file(~s[insert(:store, code: "S-1", address: build(:address, country: "PT"))])},
          {"test/b_test.exs", async_file(~s[insert(:store, code: "S-1", address: build(:address, country: "ES"))])}
        ],
        @stores
      )
    )
  end

  test "does not report a store code without a country" do
    without_country = "insert(:store, code: \"S-1\", address: build(:address, country: nil))"

    refute_issues(
      run_on(
        [
          {"test/a_test.exs", async_file(without_country)},
          {"test/b_test.exs", async_file(without_country)}
        ],
        @stores
      )
    )
  end

  describe "with configured owner tables" do
    test "reports factories mapped to the same table" do
      assert [_first, _second] =
               run_on(
                 [
                   {"test/a_test.exs", async_file("insert(:member, email: \"alice@example.com\")")},
                   {"test/b_test.exs", async_file("insert(:member, email: \"alice@example.com\")")}
                 ],
                 owner_tables: %{"member" => "users"},
                 unique_fields: %{"users" => [:email]}
               )
    end

    test "does not map unconfigured factories" do
      refute_issues(
        run_on(
          [
            {"test/a_test.exs", async_file("insert(:user, email: \"alice@example.com\")")},
            {"test/b_test.exs", async_file("insert(:user, email: \"alice@example.com\")")}
          ],
          owner_tables: %{"member" => "users"},
          unique_fields: %{"users" => [:email]}
        )
      )
    end
  end

  describe "with configured unique fields" do
    test "reports a configured column" do
      assert [_first, _second] =
               run_on(
                 [
                   {"test/a_test.exs", async_file("insert(:post, title: \"Hello\")")},
                   {"test/b_test.exs", async_file("insert(:post, title: \"Hello\")")}
                 ],
                 unique_fields: %{"post" => [:title]}
               )
    end

    test "does not report an unconfigured column" do
      refute_issues(
        run_on(
          [
            {"test/a_test.exs", async_file("insert(:user, email: \"alice@example.com\")")},
            {"test/b_test.exs", async_file("insert(:user, email: \"alice@example.com\")")}
          ],
          unique_fields: %{"post" => [:title]}
        )
      )
    end
  end

  describe "with configured param map fields" do
    test "reports a configured key" do
      assert [_first, _second] =
               run_on(
                 [
                   {"test/a_test.exs", async_file("Tokens.create(%{token: \"t-1\"})")},
                   {"test/b_test.exs", async_file(~s[perform(%{"token" => "t-1"})])}
                 ],
                 param_map_fields: ["token"]
               )
    end

    test "does not report a key that is not configured" do
      refute_issues(
        run_on(
          [
            {"test/a_test.exs", async_file("Customers.create(%{external_id: \"ext-1234\"})")},
            {"test/b_test.exs", async_file("Customers.create(%{external_id: \"ext-1234\"})")}
          ],
          param_map_fields: ["token"]
        )
      )
    end
  end

  describe "with configured id fields" do
    test "reports a string id on a configured owner" do
      assert [_first, _second] =
               run_on(
                 [
                   {"test/a_test.exs", async_file("insert(:team, id: \"team-1\")")},
                   {"test/b_test.exs", async_file("insert(:team, id: \"team-1\")")}
                 ],
                 unique_fields: %{"team" => [:id]}
               )
    end

    test "does not report a string id on an owner that is not configured" do
      refute_issues(
        run_on(
          [
            {"test/a_test.exs", async_file("insert(:account, id: \"acct-1\")")},
            {"test/b_test.exs", async_file("insert(:account, id: \"acct-1\")")}
          ],
          unique_fields: %{"team" => [:id]}
        )
      )
    end
  end

  describe "with configured scoped unique fields" do
    test "does not report a configured scoped field in different scopes" do
      refute_issues(
        run_on(
          [
            {"test/a_test.exs", async_file(~s[insert(:warehouse, code: "W-1", location: %{country: "FR"})])},
            {"test/b_test.exs", async_file(~s[insert(:warehouse, code: "W-1", location: %{country: "DE"})])}
          ],
          @scoped
        )
      )
    end

    test "reports a configured scoped field on the default scope" do
      issues =
        run_on(
          [
            {"test/a_test.exs", async_file("insert(:warehouse, code: \"W-1\")")},
            {"test/b_test.exs",
             async_file(~s[insert(:warehouse, code: "W-1", location: build(:location, country: "US"))])}
          ],
          @scoped
        )

      assert [first, _second] = Enum.sort_by(issues, & &1.filename)
      assert first.message =~ "US/W-1"
    end

    test "does not scope a field that is not configured" do
      assert [_first, _second] =
               run_on(
                 [
                   {"test/a_test.exs",
                    async_file(~s[insert(:store, code: "S-1", address: build(:address, country: "PT"))])},
                   {"test/b_test.exs",
                    async_file(~s[insert(:store, code: "S-1", address: build(:address, country: "ES"))])}
                 ],
                 @scoped
               )
    end
  end

  defp run_on_users(files), do: run_on(files, @users)

  defp run_on(files, params) do
    files
    |> Enum.map(fn {filename, source} -> to_source_file(source, filename) end)
    |> run_check(ExMachinaAndEctoUniqueValueCollision, params)
  end

  defp async_file(body) do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      test "x" do
        #{body}
      end
    end
    """
  end

  defp sync_file(body) do
    """
    defmodule SomeTest do
      use ExUnit.Case

      test "x" do
        #{body}
      end
    end
    """
  end
end
