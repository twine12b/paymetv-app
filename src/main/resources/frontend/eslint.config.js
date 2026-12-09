import js from "@eslint/js";
import globals from "globals";
import tseslint from "typescript-eslint";
import eslintReact from "@eslint-react/eslint-plugin";

export default tseslint.config(
    // Ignore generated output and dependencies
    { ignores: ["dist/**", "node_modules/**"] },

    // Plain JavaScript / JSX
    {
      files: ["**/*.{js,mjs,cjs,jsx}"],
      extends: [js.configs.recommended],
      languageOptions: {
        ecmaVersion: "latest",
        sourceType: "module",
        globals: { ...globals.browser, ...globals.node },
      },
    },

    // React rules for JavaScript JSX files
    {
      files: ["**/*.jsx"],
      extends: [eslintReact.configs.recommended],
    },

    // TypeScript / TSX
    {
      files: ["**/*.{ts,tsx}"],
      extends: [
        js.configs.recommended,
        ...tseslint.configs.recommended,
        eslintReact.configs["recommended-typescript"],
      ],
      languageOptions: {
        parser: tseslint.parser,
        parserOptions: {
          ecmaVersion: "latest",
          sourceType: "module",
          ecmaFeatures: { jsx: true },
        },
        globals: { ...globals.browser, ...globals.node },
      },
      rules: {
        "arrow-body-style": ["error", "as-needed"],
        "@typescript-eslint/no-unused-vars": [
          "warn",
          { argsIgnorePattern: "^_", varsIgnorePattern: "^_" },
        ],
        "@typescript-eslint/no-explicit-any": "warn",
      },
    },
);