defmodule AshPhoenixTranslations.PostgresTest do
  use ExUnit.Case, async: false

  @moduletag :postgres

  defmodule Repo do
    use AshPostgres.Repo,
      otp_app: :ash_phoenix_translations,
      warn_on_missing_ash_functions?: false

    def min_pg_version, do: %Version{major: 16, minor: 0, patch: 0}
  end

  defmodule Domain do
    use Ash.Domain, validate_config_inclusion?: false

    resources do
      resource AshPhoenixTranslations.PostgresTest.Product
    end
  end

  defmodule Product do
    use Ash.Resource,
      domain: Domain,
      data_layer: AshPostgres.DataLayer,
      extensions: [AshPhoenixTranslations]

    postgres do
      repo(Repo)
      table "ash_translation_test_products"
    end

    translations do
      translatable_attribute :name, :string, locales: [:en, :fr, :es]
      backend :database
    end

    attributes do
      uuid_primary_key :id
    end

    actions do
      defaults [:read, create: [:name_translations]]

      update :update_translation do
        require_atomic? false
        argument :attribute, :atom, allow_nil?: false
        argument :locale, :atom, allow_nil?: false
        argument :value, :string
      end
    end
  end

  setup do
    start_supervised!(
      {Repo, url: System.fetch_env!("ASH_POSTGRES_TEST_URL"), pool: Ecto.Adapters.SQL.Sandbox}
    )

    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)

    Repo.query!("""
    CREATE TABLE ash_translation_test_products (
      id uuid PRIMARY KEY,
      name_translations jsonb NOT NULL
    )
    """)

    :ok
  end

  test "JSONB translations survive reload and a single-locale update" do
    created = Ash.create!(Product, %{name_translations: %{en: "Hello", fr: "Bonjour"}})
    product = Ash.get!(Product, created.id)

    assert Repo.query!("SELECT name_translations FROM ash_translation_test_products").rows == [
             [%{"en" => "Hello", "fr" => "Bonjour"}]
           ]

    assert product.name_translations == %{en: "Hello", fr: "Bonjour"}
    assert AshPhoenixTranslations.translate(product, :fr).name == "Bonjour"
    assert AshPhoenixTranslations.translate(product, :es).name == "Hello"
    assert_in_delta AshPhoenixTranslations.translation_completeness(product), 66.67, 0.01

    updated =
      Ash.update!(product, %{attribute: :name, locale: :fr, value: "Salut"},
        action: :update_translation
      )

    assert updated.name_translations == %{en: "Hello", fr: "Salut"}
    assert Ash.get!(Product, created.id).name_translations == updated.name_translations
  end
end
