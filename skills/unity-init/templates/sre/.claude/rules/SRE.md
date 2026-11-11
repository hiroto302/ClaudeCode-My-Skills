# SRE運用ルール

## IAMロールのPermissions Boundary

AWSのIAMロールを作成・変更するときは、必ず `sre-developer-permissions-boundary` をPermissions Boundaryとしてアタッチする。

### 適用範囲

IaCツールの種類を問わず、IAMロールが作られる経路すべてが対象で、例外はない。

- コードで明示的に定義するロール
- ツールやフレームワークが暗黙に生成するロール（Lambda関数の実行ロール、ECSタスクロール、CodeBuildのサービスロールなど）
- モジュール・コンストラクト・サードパーティライブラリ経由で作られるロール
- 既存ロールのARNを参照して使う場合は、そのロール側にBoundaryが付いていることを確認する

このドキュメントに書かれていないツールでも同じルールが適用される。ロールが作られているかは、ツール固有の書き方ではなく「`sts:AssumeRole` を許可する trust policy（AssumeRolePolicy）が定義されているか」で判断する。

### ルール

- ARNは `arn:aws:iam::<アカウントID>:policy/sre-developer-permissions-boundary`。アカウントIDは案件・環境ごとに異なるため、ハードコードせず実行時のアカウントIDから組み立てる
- Boundaryは許可ポリシーの代わりにはならない。許可ポリシーとは別に、Permissions Boundaryの指定箇所にアタッチする
- ツールにスタック全体へ一括適用する仕組みがあれば、ロールごとの個別指定ではなく一括適用を使う。一括適用がなければ、すべてのロールに個別に指定する
- Boundary未アタッチのロールを見つけたら、そのロールを扱う変更の中でアタッチする
- Boundary未アタッチのロールはデプロイが失敗する前提で運用されている

### ツール別の例（網羅ではない）

使っているツールの公式ドキュメントで「permissions boundary」の指定方法と、ロール全体に変換を適用する仕組み（aspect / transform / transformation / globals など）を確認する。

- CDK / SST v2: スタック内で `iam.PermissionsBoundary.of(stack).apply(iam.ManagedPolicy.fromManagedPolicyName(stack, "Boundary", "sre-developer-permissions-boundary"))` を呼ぶ。スタック配下で暗黙に生成されるロールにも適用される
- SST v3: `sst.config.ts` の `run` の先頭で `$transform(aws.iam.Role, (args) => { args.permissionsBoundary = boundaryArn; })` を呼ぶ。`boundaryArn` は `$interpolate` と `aws.getCallerIdentityOutput().accountId` で組み立てる
- Pulumi: スタック変換（`pulumi.runtime.registerStackTransformation` など）で `aws.iam.Role` の `permissionsBoundary` を一括設定する
- Terraform / OpenTofu: `aws_iam_role` の `permissions_boundary` に指定する。アカウントIDは `data.aws_caller_identity.current.account_id` から取得する。モジュール経由の場合は、そのモジュールがBoundaryを受け取る変数（`role_permissions_boundary_arn` など、名前はモジュールごとに異なる）を確認する
- Serverless Framework: `provider.iam.role.permissionsBoundary` に指定する。アカウントIDは `${aws:accountId}` を使う。`functions.<name>.role` で個別ロールを指定している場合は、そのロール側にも必要
- CloudFormation / SAM: `AWS::IAM::Role` の `PermissionsBoundary` に `!Sub arn:aws:iam::${AWS::AccountId}:policy/sre-developer-permissions-boundary` を指定する。SAMが暗黙に生成するロールは `Globals.Function.PermissionsBoundary` か各 `AWS::Serverless::Function` の `PermissionsBoundary` で指定する
