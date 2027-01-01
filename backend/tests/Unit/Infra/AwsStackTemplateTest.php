<?php

/**
 * Static checks for the CloudFormation templates in infra/aws/.
 *
 * Nothing is deployed yet and no template linter is installed, so this file
 * is what stands between a typo in a template and a failed (or unsafe) stack.
 */

namespace Tests\Unit\Infra;

use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\Attributes\Test;
use PHPUnit\Framework\TestCase;

/**
 * Pins the shape and the safety rules of the AWS step-1 templates.
 *
 * 1. Both templates are valid, small enough, self-describing and free of
 *    dangling references (the job a linter would do).
 * 2. No secret travels in a parameter, and nothing has a hardcoded name.
 * 3. The server stack stays closed: only the load balancer faces the
 *    internet, no SSH, least-privilege role, IMDSv2, encrypted disks.
 * 4. The sizes agreed with the AWS architect stay as agreed (2 zones,
 *    API 1 to 2 servers, one live server).
 * 5. GitHub pushes images without a stored key, and only from this
 *    repository's AWS branch.
 */
class AwsStackTemplateTest extends TestCase
{
    private const DIR = __DIR__.'/../../../../infra/aws/';

    private const STEP1 = 'step1-server.template.json';

    private const SHARED = 'shared.template.json';

    /** CloudFormation refuses a template body larger than this. */
    private const MAX_BYTES = 51200;

    private const CONTEXT = 'com.aws.cloudformation.Context';

    private const PSEUDO_PARAMETERS = [
        'AWS::AccountId', 'AWS::NoValue', 'AWS::NotificationARNs', 'AWS::Partition',
        'AWS::Region', 'AWS::StackId', 'AWS::StackName', 'AWS::URLSuffix',
    ];

    private const INTRINSICS = [
        'Fn::And', 'Fn::Base64', 'Fn::Cidr', 'Fn::Equals', 'Fn::FindInMap', 'Fn::GetAtt', 'Fn::GetAZs',
        'Fn::If', 'Fn::ImportValue', 'Fn::Join', 'Fn::Not', 'Fn::Or', 'Fn::Select', 'Fn::Split', 'Fn::Sub',
    ];

    /** Attributes Fn::GetAtt may read, per resource type. Add a line when a template needs a new one. */
    private const ATTRIBUTES = [
        'AWS::EC2::VPC' => ['CidrBlock'],
        'AWS::EC2::SecurityGroup' => ['GroupId'],
        'AWS::EC2::LaunchTemplate' => ['LatestVersionNumber'],
        'AWS::ElasticLoadBalancingV2::LoadBalancer' => ['DNSName'],
        'AWS::IAM::InstanceProfile' => ['Arn'],
        'AWS::IAM::Role' => ['Arn'],
        'AWS::Logs::LogGroup' => ['Arn'],
        'AWS::ECR::Repository' => ['Arn', 'RepositoryUri'],
    ];

    /** Properties that fix a resource's physical name, which blocks replacement and a second stack. */
    private const NAME_PROPERTIES = [
        'Name', 'GroupName', 'RoleName', 'InstanceProfileName', 'LaunchTemplateName', 'AutoScalingGroupName',
        'LoadBalancerName', 'LogGroupName', 'RepositoryName', 'BucketName', 'TableName', 'FunctionName',
    ];

    /**
     * Both templates, for the checks every template must pass.
     *
     * @return array<string, array{string}>
     */
    public static function templates(): array
    {
        return ['step 1 server' => [self::STEP1], 'shared' => [self::SHARED]];
    }

    /** A template CloudFormation cannot parse, or that is too big to send, never deploys. */
    #[Test]
    #[DataProvider('templates')]
    public function template_is_valid_json_under_the_size_limit(string $file): void
    {
        $raw = file_get_contents(self::DIR.$file);

        $this->assertJson($raw);
        $this->assertLessThan(self::MAX_BYTES, strlen($raw));
    }

    /** The description says what the stack is; the marker says which toolkit version wrote it. */
    #[Test]
    #[DataProvider('templates')]
    public function template_has_a_description_and_the_toolkit_marker(string $file): void
    {
        $template = self::template($file);

        $this->assertNotSame('', trim($template['Description']));
        $this->assertLessThanOrEqual(1024, strlen($template['Description']));
        $this->assertSame('aws-cloudformation@3', $template['Metadata']['AWSToolsMetrics']['AWSAgentToolkit']);
    }

    /** House rule: no long dashes in anything a person reads, descriptions included. */
    #[Test]
    #[DataProvider('templates')]
    public function template_has_no_long_dashes(string $file): void
    {
        $this->assertSame(0, preg_match('/[\x{2013}\x{2014}]/u', file_get_contents(self::DIR.$file)));
    }

    /** Every resource records why it exists, so the next reader does not have to guess. */
    #[Test]
    #[DataProvider('templates')]
    public function every_resource_has_an_aws_type_and_says_why_it_exists(string $file): void
    {
        $undocumented = array_filter(self::template($file)['Resources'], function (array $resource): bool {
            $context = $resource['Metadata'][self::CONTEXT] ?? [];
            $must = $context['must'] ?? [];

            return ! str_starts_with($resource['Type'] ?? '', 'AWS::')
                || trim($context['why'] ?? '') === ''
                || ! is_array($must) || ! array_is_list($must) || $must !== array_filter($must, 'is_string');
        });

        $this->assertSame([], array_keys($undocumented));
    }

    /** A parameter nobody explains, or nobody reads, is a trap for whoever deploys. */
    #[Test]
    #[DataProvider('templates')]
    public function every_parameter_has_a_type_and_a_description_and_is_used(string $file): void
    {
        $template = self::template($file);
        $used = [...self::valuesOf($template, 'Ref'), ...self::subVariables($template)];

        $bad = array_filter(
            $template['Parameters'] ?? [],
            fn (array $parameter, string $name): bool => trim($parameter['Type'] ?? '') === ''
                || trim($parameter['Description'] ?? '') === ''
                || ! in_array($name, $used, true),
            ARRAY_FILTER_USE_BOTH,
        );

        $this->assertSame([], array_keys($bad));
    }

    /** Parameter values show up in the console and in logs, so a secret may only be pointed at by name. */
    #[Test]
    #[DataProvider('templates')]
    public function no_parameter_is_named_like_a_secret_value(string $file): void
    {
        $parameters = self::template($file)['Parameters'] ?? [];

        $suspects = array_filter(
            array_keys($parameters),
            fn (string $name): bool => preg_match('/key|secret|password|token/i', $name) === 1
                && ! str_ends_with($name, 'Parameter'),
        );

        $this->assertSame([], array_values($suspects), 'Pass the NAME of a Parameter Store entry (FooParameter), never the value.');
        $this->assertSame([], array_keys(array_filter($parameters, fn (array $p): bool => isset($p['NoEcho']))));
    }

    /** The only default anywhere is the public path of the Amazon Linux image, which is not a secret. */
    #[Test]
    public function the_only_parameter_default_is_the_public_server_image_path(): void
    {
        $defaults = fn (string $file): array => array_filter(
            array_map(fn (array $p) => $p['Default'] ?? null, self::template($file)['Parameters'] ?? []),
        );

        $this->assertSame(
            ['AmiId' => '/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64'],
            $defaults(self::STEP1),
        );
        $this->assertSame([], $defaults(self::SHARED));
    }

    /** A fixed name stops CloudFormation replacing the resource and stops staging and production coexisting. */
    #[Test]
    #[DataProvider('templates')]
    public function no_resource_has_a_hardcoded_physical_name(string $file): void
    {
        $named = [];
        foreach (self::template($file)['Resources'] as $id => $resource) {
            foreach (self::NAME_PROPERTIES as $property) {
                // A Ref here points at another resource (a scaling policy naming its group): not a name of its own.
                if (isset($resource['Properties'][$property]) && ! isset($resource['Properties'][$property]['Ref'])) {
                    $named[] = "$id.$property";
                }
            }
        }

        $this->assertSame([], $named);
    }

    /** A misspelled function name is kept as plain data, so the reference checks below would never see it. */
    #[Test]
    #[DataProvider('templates')]
    public function every_function_is_a_real_cloudformation_function(string $file): void
    {
        $unknown = [];
        foreach (self::nodes(self::template($file)) as $node) {
            foreach (array_keys($node) as $key) {
                if (str_starts_with((string) $key, 'Fn::') && ! in_array($key, self::INTRINSICS, true)) {
                    $unknown[] = $key;
                }
            }
        }

        $this->assertSame([], $unknown);
    }

    /** A Ref to a name that does not exist fails the whole deploy. */
    #[Test]
    #[DataProvider('templates')]
    public function every_ref_names_a_parameter_a_resource_or_a_pseudo_parameter(string $file): void
    {
        $template = self::template($file);

        $this->assertSame([], array_values(array_diff(self::valuesOf($template, 'Ref'), self::names($template))));
    }

    /** Fn::GetAtt (and ${Resource.Attribute}) must read a real attribute of a resource in the same template. */
    #[Test]
    #[DataProvider('templates')]
    public function every_get_att_names_an_existing_resource_and_a_known_attribute(string $file): void
    {
        $template = self::template($file);

        $unknown = array_filter(self::attributeReads($template), function (string $read) use ($template): bool {
            [$id, $attribute] = explode('.', $read, 2);

            return ! in_array($attribute, self::ATTRIBUTES[$template['Resources'][$id]['Type'] ?? ''] ?? [], true);
        });

        $this->assertSame([], array_values($unknown));
    }

    /** Every ${Name} inside Fn::Sub must resolve, or the deploy fails. */
    #[Test]
    #[DataProvider('templates')]
    public function every_sub_variable_resolves(string $file): void
    {
        $template = self::template($file);
        $plain = array_filter(self::subVariables($template), fn (string $name): bool => ! str_contains($name, '.'));

        $this->assertSame([], array_values(array_diff($plain, self::names($template))));
    }

    /** DependsOn may only name a resource of the same template. */
    #[Test]
    #[DataProvider('templates')]
    public function every_depends_on_names_an_existing_resource(string $file): void
    {
        $resources = self::template($file)['Resources'];
        $targets = array_merge(...array_values(array_map(fn (array $r): array => (array) ($r['DependsOn'] ?? []), $resources)));

        $this->assertSame([], array_values(array_diff($targets, array_keys($resources))));
    }

    /** The internet reaches the load balancer on the two web ports and nothing else. */
    #[Test]
    public function only_the_load_balancer_accepts_traffic_from_the_internet_on_80_and_443(): void
    {
        $open = array_filter(
            self::ingressRules(self::template(self::STEP1)),
            fn (array $rule): bool => ($rule['CidrIp'] ?? '') === '0.0.0.0/0' || ($rule['CidrIpv6'] ?? '') === '::/0',
        );

        $this->assertSame(
            [['LoadBalancerSecurityGroup', 80, 80], ['LoadBalancerSecurityGroup', 443, 443]],
            array_map(fn (array $r): array => [$r['Group'], $r['FromPort'] ?? null, $r['ToPort'] ?? null], array_values($open)),
        );
    }

    /** Admin access is Session Manager; an SSH port, from anywhere, is never opened. */
    #[Test]
    public function no_inbound_rule_covers_the_ssh_port(): void
    {
        // A rule without ports (protocol -1) means every port, 22 included.
        $ssh = array_filter(
            self::ingressRules(self::template(self::STEP1)),
            fn (array $rule): bool => ($rule['FromPort'] ?? 0) <= 22 && ($rule['ToPort'] ?? 65535) >= 22,
        );

        $this->assertSame([], array_column($ssh, 'Group'));
    }

    /** The servers take traffic from the load balancer's group only, never from an address range. */
    #[Test]
    public function servers_accept_only_port_8080_from_the_load_balancer(): void
    {
        $rules = array_filter(
            self::ingressRules(self::template(self::STEP1)),
            fn (array $rule): bool => $rule['Group'] === 'InstanceSecurityGroup',
        );

        $this->assertSame([[
            'Group' => 'InstanceSecurityGroup',
            'IpProtocol' => 'tcp',
            'FromPort' => 8080,
            'ToPort' => 8080,
            'SourceSecurityGroupId' => ['Fn::GetAtt' => ['LoadBalancerSecurityGroup', 'GroupId']],
        ]], array_values($rules));
    }

    /** IMDSv2 stops a server-side request forgery from stealing the role; disks are encrypted; credits cannot bill extra. */
    #[Test]
    public function launch_templates_require_imdsv2_encrypted_disks_and_standard_credits(): void
    {
        $launchTemplates = self::ofType(self::template(self::STEP1), 'AWS::EC2::LaunchTemplate');

        $this->assertSame(['ApiLaunchTemplate', 'LiveLaunchTemplate'], array_keys($launchTemplates));
        foreach ($launchTemplates as $id => $resource) {
            $data = $resource['Properties']['LaunchTemplateData'];

            $this->assertSame('t4g.small', $data['InstanceType'], $id);
            $this->assertSame('required', $data['MetadataOptions']['HttpTokens'], $id);
            $this->assertSame(2, $data['MetadataOptions']['HttpPutResponseHopLimit'], $id);
            $this->assertSame('standard', $data['CreditSpecification']['CpuCredits'], $id);
            $this->assertSame([true], array_column(array_column($data['BlockDeviceMappings'], 'Ebs'), 'Encrypted'), $id);
            $this->assertSame([['Ref' => 'InstanceSecurityGroup']], $data['NetworkInterfaces'][0]['Groups'], $id);
        }
    }

    /** UserData is readable by anyone who can describe the server, so it carries names and never a secret. */
    #[Test]
    public function each_server_hands_over_to_boot_sh_in_its_own_role_and_reads_no_secret(): void
    {
        $template = self::template(self::STEP1);

        foreach (['ApiLaunchTemplate' => 'api', 'LiveLaunchTemplate' => 'live'] as $id => $role) {
            $userData = $template['Resources'][$id]['Properties']['LaunchTemplateData']['UserData'];
            $lines = $userData['Fn::Base64']['Fn::Join'][1];

            $this->assertSame('#!/bin/bash', $lines[0], $id);
            $this->assertContains("/opt/reacti-host/boot.sh $role \"\$ENV_NAME\" \"\$IMAGE\" \"\$REGION\"", $lines, $id);
            $this->assertSame(['ImageUri', 'AWS::Region', 'AWS::StackName', 'EnvName', 'LogGroup'], self::subVariables($userData), $id);
            $this->assertStringNotContainsString('resolve:', json_encode($userData), $id);
        }
    }

    /** Amazon Linux 2023 has no sshfs package: the host gets docker and fuse3, and sshfs runs from the app image. */
    #[Test]
    public function each_server_installs_docker_and_fuse3_and_no_sshfs_package(): void
    {
        $template = self::template(self::STEP1);

        foreach (['ApiLaunchTemplate', 'LiveLaunchTemplate'] as $id) {
            $userData = $template['Resources'][$id]['Properties']['LaunchTemplateData']['UserData'];
            $lines = array_filter($userData['Fn::Base64']['Fn::Join'][1], 'is_string');

            $this->assertSame(['dnf install -y docker fuse3'], array_values(preg_grep('/\b(dnf|yum)\b/', $lines)), $id);
            $this->assertSame([], preg_grep('/sshfs/i', $lines), $id);
        }
    }

    /** A version change removes the old server only once the new one reports that it answers; a start that fails anywhere fails the change. */
    #[Test]
    public function a_version_change_waits_until_each_new_server_signals_that_it_answers(): void
    {
        $resources = self::template(self::STEP1)['Resources'];

        foreach (['Api' => 'api', 'Live' => 'live'] as $kind => $role) {
            $update = $resources[$kind.'AutoScalingGroup']['UpdatePolicy']['AutoScalingRollingUpdate'];
            $lines = $resources[$kind.'LaunchTemplate']['Properties']['LaunchTemplateData']['UserData']['Fn::Base64']['Fn::Join'][1];
            $trap = ['Fn::Sub' => "trap '/opt/aws/bin/cfn-signal -e \$? --stack \${AWS::StackName} --resource {$kind}AutoScalingGroup --region \"\$REGION\" || true' EXIT"];

            $this->assertTrue($update['WaitOnResourceSignals'], $kind);
            // With the signal switched on this is the time limit for it, not a fixed pause.
            $this->assertSame('PT15M', $update['PauseTime'], $kind);
            // Set before the first step that can fail, so a failed install or pull is reported too.
            $this->assertContains($trap, $lines, $kind);
            $this->assertLessThan(array_search('dnf install -y docker fuse3', $lines, true), array_search($trap, $lines, true), $kind);
            // An exec would replace the script, and its EXIT trap would never run.
            $this->assertSame([], preg_grep('/\bexec\b/', array_filter($lines, 'is_string')), $kind);
            // The 15 seconds cover the load balancer's own two checks, 5 seconds apart.
            $this->assertSame([
                "/opt/reacti-host/boot.sh $role \"\$ENV_NAME\" \"\$IMAGE\" \"\$REGION\"",
                "timeout 180 bash -c 'until curl -fsS -o /dev/null http://127.0.0.1:8080/up; do sleep 2; done'",
                'sleep 15',
                '',
            ], array_slice($lines, -4), $kind);
        }
    }

    /** A NAT gateway costs more than the servers; step 1 uses public subnets on purpose. */
    #[Test]
    public function stack_has_no_nat_gateway(): void
    {
        $this->assertSame([], self::ofType(self::template(self::STEP1), 'AWS::EC2::NatGateway'));
    }

    /** No server ever gets admin rights, in either template. */
    #[Test]
    #[DataProvider('templates')]
    public function template_never_grants_administrator_access(string $file): void
    {
        $this->assertStringNotContainsString('AdministratorAccess', file_get_contents(self::DIR.$file));
    }

    /** Least privilege: every statement names its actions, and only the ECR login (which AWS cannot scope) uses Resource "*". */
    #[Test]
    public function iam_statements_have_no_star_action_and_only_the_ecr_login_has_a_star_resource(): void
    {
        $starActions = [];
        $starResources = [];
        foreach ([self::STEP1, self::SHARED] as $file) {
            foreach (self::nodes(self::template($file)) as $node) {
                if (! isset($node['Effect'])) {
                    continue;
                }
                // A statement without Action (NotAction) allows almost everything: count it as a star.
                $actions = (array) ($node['Action'] ?? '*');
                if (preg_grep('/\*/', $actions) !== []) {
                    $starActions[] = $actions;
                }
                if (in_array('*', (array) ($node['Resource'] ?? []), true)) {
                    $starResources[] = $actions;
                }
            }
        }

        $this->assertSame([], $starActions);
        // One per role: the servers' pull role and GitHub's push role.
        $this->assertSame([['ecr:GetAuthorizationToken'], ['ecr:GetAuthorizationToken']], $starResources);
    }

    /** The one managed policy is the Session Manager one; settings are readable for this environment only. */
    #[Test]
    public function server_role_has_only_session_manager_and_reads_only_its_own_settings(): void
    {
        $role = self::template(self::STEP1)['Resources']['InstanceRole']['Properties'];
        $statements = array_column($role['Policies'][0]['PolicyDocument']['Statement'], null, 'Sid');

        $this->assertSame(
            [['Fn::Sub' => 'arn:${AWS::Partition}:iam::aws:policy/AmazonSSMManagedInstanceCore']],
            $role['ManagedPolicyArns'],
        );
        $this->assertCount(1, $role['Policies']);
        $this->assertSame(['EcrLogin', 'EcrPull', 'ReadSettings', 'DecryptSettings', 'WriteLogs'], array_keys($statements));
        $this->assertSame(['Ref' => 'ImageRepositoryArn'], $statements['EcrPull']['Resource']);
        $this->assertSame([
            ['Fn::Sub' => 'arn:${AWS::Partition}:ssm:${AWS::Region}:${AWS::AccountId}:parameter/reacti/${EnvName}/app'],
            ['Fn::Sub' => 'arn:${AWS::Partition}:ssm:${AWS::Region}:${AWS::AccountId}:parameter/reacti/${EnvName}/app/*'],
            ['Fn::Sub' => 'arn:${AWS::Partition}:ssm:${AWS::Region}:${AWS::AccountId}:parameter/reacti/${EnvName}/host/*'],
        ], $statements['ReadSettings']['Resource']);
        $this->assertSame(
            ['Fn::Sub' => 'arn:${AWS::Partition}:kms:${AWS::Region}:${AWS::AccountId}:key/*'],
            $statements['DecryptSettings']['Resource'],
        );
        $this->assertSame(
            ['StringEquals' => ['kms:ViaService' => ['Fn::Sub' => 'ssm.${AWS::Region}.amazonaws.com']]],
            $statements['DecryptSettings']['Condition'],
        );
        $this->assertSame(['Fn::GetAtt' => ['LogGroup', 'Arn']], $statements['WriteLogs']['Resource']);
    }

    /** A load balancer needs two zones; two subnets in the same zone would fail the deploy. */
    #[Test]
    public function there_are_exactly_two_subnets_in_two_different_zones(): void
    {
        $subnets = self::ofType(self::template(self::STEP1), 'AWS::EC2::Subnet');

        $this->assertSame([
            'SubnetA' => ['Fn::Select' => [0, ['Fn::GetAZs' => '']]],
            'SubnetB' => ['Fn::Select' => [1, ['Fn::GetAZs' => '']]],
        ], array_map(fn (array $subnet) => $subnet['Properties']['AvailabilityZone'], $subnets));
    }

    /** The agreed size: one API server, a second under load, health decided by the load balancer, one always in service. */
    #[Test]
    public function api_group_runs_one_to_two_servers_behind_the_load_balancer_health_check(): void
    {
        $template = self::template(self::STEP1);
        $group = $template['Resources']['ApiAutoScalingGroup'];
        $properties = $group['Properties'];

        $this->assertSame('1', $properties['MinSize']);
        $this->assertSame('2', $properties['MaxSize']);
        $this->assertArrayNotHasKey('DesiredCapacity', $properties);
        $this->assertSame('ELB', $properties['HealthCheckType']);
        // A start takes about 5 minutes plus the readiness wait; judging health earlier replaces a server that is still starting.
        $this->assertSame(600, $properties['HealthCheckGracePeriod']);
        // Start-up CPU must not count toward the scaling target, or every new server launches a second one.
        $this->assertSame(300, $properties['DefaultInstanceWarmup']);
        $this->assertSame([['Ref' => 'SubnetA'], ['Ref' => 'SubnetB']], $properties['VPCZoneIdentifier']);
        $this->assertSame([['Ref' => 'ApiTargetGroup']], $properties['TargetGroupARNs']);
        $this->assertSame(['Fn::GetAtt' => ['ApiLaunchTemplate', 'LatestVersionNumber']], $properties['LaunchTemplate']['Version']);
        $this->assertSame(1, $group['UpdatePolicy']['AutoScalingRollingUpdate']['MinInstancesInService']);
        $this->assertSame(
            'ASGAverageCPUUtilization',
            $template['Resources']['ApiCpuScaling']['Properties']['TargetTrackingConfiguration']['PredefinedMetricSpecification']['PredefinedMetricType'],
        );
    }

    /** Reverb keeps its connections in memory: exactly one live server until a shared Redis exists. */
    #[Test]
    public function live_group_runs_exactly_one_server(): void
    {
        $group = self::template(self::STEP1)['Resources']['LiveAutoScalingGroup'];
        $properties = $group['Properties'];

        $this->assertSame(['1', '1', '1'], [$properties['MinSize'], $properties['MaxSize'], $properties['DesiredCapacity']]);
        $this->assertSame('ELB', $properties['HealthCheckType']);
        $this->assertSame([['Ref' => 'LiveTargetGroup']], $properties['TargetGroupARNs']);
        $this->assertSame(['Fn::GetAtt' => ['LiveLaunchTemplate', 'LatestVersionNumber']], $properties['LaunchTemplate']['Version']);
        $this->assertSame(0, $group['UpdatePolicy']['AutoScalingRollingUpdate']['MinInstancesInService']);
    }

    /** Closed by default: plain HTTP is redirected and an HTTPS request matching no rule gets 403. */
    #[Test]
    public function http_redirects_to_https_and_https_answers_403_by_default(): void
    {
        $resources = self::template(self::STEP1)['Resources'];
        $https = $resources['HttpsListener']['Properties'];

        $this->assertSame(
            [['Type' => 'redirect', 'RedirectConfig' => ['Protocol' => 'HTTPS', 'Port' => '443', 'StatusCode' => 'HTTP_301']]],
            $resources['HttpListener']['Properties']['DefaultActions'],
        );
        $this->assertSame('fixed-response', $https['DefaultActions'][0]['Type']);
        $this->assertSame('403', $https['DefaultActions'][0]['FixedResponseConfig']['StatusCode']);
        $this->assertCount(1, $https['DefaultActions']);
        $this->assertSame('ELBSecurityPolicy-TLS13-1-2-2021-06', $https['SslPolicy']);
        $this->assertSame([['CertificateArn' => ['Ref' => 'CertificateArn']]], $https['Certificates']);
    }

    /** Staging's live host is ws-staging, not ws.: both forms must reach Reverb, and no API host may. */
    #[Test]
    public function the_live_rule_matches_the_production_and_the_staging_live_hosts_only(): void
    {
        $rules = self::ofType(self::template(self::STEP1), 'AWS::ElasticLoadBalancingV2::ListenerRule');
        $patterns = $rules['LiveRule']['Properties']['Conditions'][0]['HostHeaderConfig']['Values'];
        $matches = static fn (string $host): bool => array_filter($patterns, static fn (string $p): bool => fnmatch($p, $host)) !== [];

        foreach (['ws.reacti.io', 'ws-staging.reacti.io', 'ws-aws-staging.reacti.io'] as $live) {
            $this->assertTrue($matches($live), $live);
        }
        foreach (['reacti.io', 'staging.reacti.io', 'aws-staging.reacti.io'] as $api) {
            $this->assertFalse($matches($api), $api);
        }
    }

    /** The two doors through the 403: the ws. host to Reverb, and the Cloudflare header (read from Parameter Store) to the API. */
    #[Test]
    public function only_the_ws_host_and_the_edge_header_are_forwarded(): void
    {
        $rules = self::ofType(self::template(self::STEP1), 'AWS::ElasticLoadBalancingV2::ListenerRule');

        $this->assertSame(['LiveRule', 'ApiRule'], array_keys($rules));
        $this->assertSame(
            [['Field' => 'host-header', 'HostHeaderConfig' => ['Values' => ['ws.reacti.io', 'ws-*.reacti.io']]]],
            $rules['LiveRule']['Properties']['Conditions'],
        );
        $this->assertSame(
            [['Type' => 'forward', 'TargetGroupArn' => ['Ref' => 'LiveTargetGroup']]],
            $rules['LiveRule']['Properties']['Actions'],
        );
        $this->assertSame([[
            'Field' => 'http-header',
            'HttpHeaderConfig' => [
                'HttpHeaderName' => 'X-Reacti-Edge',
                'Values' => [['Fn::Sub' => '{{resolve:ssm:${EdgeSecretParameter}}}']],
            ],
        ]], $rules['ApiRule']['Properties']['Conditions']);
        $this->assertSame(
            [['Type' => 'forward', 'TargetGroupArn' => ['Ref' => 'ApiTargetGroup']]],
            $rules['ApiRule']['Properties']['Actions'],
        );
        $this->assertLessThan($rules['ApiRule']['Properties']['Priority'], $rules['LiveRule']['Properties']['Priority']);
    }

    /** Both server kinds listen on 8080 and answer GET /up (Laravel's and Reverb's own health routes). */
    #[Test]
    public function both_target_groups_check_up_on_port_8080(): void
    {
        $groups = self::ofType(self::template(self::STEP1), 'AWS::ElasticLoadBalancingV2::TargetGroup');

        $this->assertSame(['ApiTargetGroup', 'LiveTargetGroup'], array_keys($groups));
        foreach ($groups as $id => $group) {
            $properties = $group['Properties'];

            $this->assertSame(
                ['instance', 8080, 'HTTP', '/up', ['HttpCode' => '200']],
                [$properties['TargetType'], $properties['Port'], $properties['Protocol'], $properties['HealthCheckPath'], $properties['Matcher']],
                $id,
            );
            $this->assertSame(
                [['Key' => 'deregistration_delay.timeout_seconds', 'Value' => '30']],
                $properties['TargetGroupAttributes'],
                $id,
            );
        }
    }

    /** A dead server stops getting traffic after about 10 seconds (two missed checks, 5 seconds apart), not 45. */
    #[Test]
    public function both_target_groups_take_a_dead_server_out_after_two_checks_five_seconds_apart(): void
    {
        foreach (self::ofType(self::template(self::STEP1), 'AWS::ElasticLoadBalancingV2::TargetGroup') as $id => $group) {
            $properties = $group['Properties'];

            // The timeout must stay below the interval, or AWS refuses the stack.
            $this->assertSame(
                [5, 3, 2, 2],
                [$properties['HealthCheckIntervalSeconds'], $properties['HealthCheckTimeoutSeconds'], $properties['UnhealthyThresholdCount'], $properties['HealthyThresholdCount']],
                $id,
            );
        }
    }

    /** The load balancer is public, spans both subnets, drops malformed headers and waits 120 s on idle connections. */
    #[Test]
    public function load_balancer_is_public_in_both_subnets_and_drops_invalid_headers(): void
    {
        $properties = self::template(self::STEP1)['Resources']['LoadBalancer']['Properties'];

        $this->assertSame('internet-facing', $properties['Scheme']);
        $this->assertSame([['Ref' => 'SubnetA'], ['Ref' => 'SubnetB']], $properties['Subnets']);
        $this->assertSame([
            'routing.http.drop_invalid_header_fields.enabled' => 'true',
            'idle_timeout.timeout_seconds' => '120',
        ], array_column($properties['LoadBalancerAttributes'], 'Value', 'Key'));
    }

    /** Logs are kept 30 days; the deploy scripts read these four outputs. */
    #[Test]
    public function logs_are_kept_30_days_and_the_stack_reports_its_entry_points(): void
    {
        $template = self::template(self::STEP1);

        $this->assertSame(30, $template['Resources']['LogGroup']['Properties']['RetentionInDays']);
        $this->assertSame(
            ['LoadBalancerDnsName', 'VpcId', 'ApiAutoScalingGroupName', 'LiveAutoScalingGroupName'],
            array_keys($template['Outputs']),
        );
    }

    /** Deleting or replacing the shared stack must never delete the images the servers run, and a pushed tag must never be pointed at another image. */
    #[Test]
    public function image_repository_is_retained_scanned_immutable_and_keeps_ten_images(): void
    {
        $template = self::template(self::SHARED);
        $repository = $template['Resources']['Repository'];
        $rules = json_decode($repository['Properties']['LifecyclePolicy']['LifecyclePolicyText'], true)['rules'];

        $this->assertSame(['Retain', 'Retain'], [$repository['DeletionPolicy'], $repository['UpdateReplacePolicy']]);
        $this->assertTrue($repository['Properties']['ImageScanningConfiguration']['ScanOnPush']);
        $this->assertSame('IMMUTABLE', $repository['Properties']['ImageTagMutability']);
        $this->assertSame(
            ['tagStatus' => 'any', 'countType' => 'imageCountMoreThan', 'countNumber' => 10],
            $rules[0]['selection'],
        );
        $this->assertCount(1, $rules);
        $this->assertSame(['RepositoryArn', 'RepositoryUri', 'ImagePushRoleArn'], array_keys($template['Outputs']));
    }

    /** Only a GitHub Actions run of this repository on this one branch may take the push role; anything looser lets other repositories push images. */
    #[Test]
    public function push_role_trusts_only_github_runs_of_this_repository_on_the_aws_branch(): void
    {
        $resources = self::template(self::SHARED)['Resources'];

        $this->assertSame(
            ['Url' => 'https://token.actions.githubusercontent.com', 'ClientIdList' => ['sts.amazonaws.com']],
            $resources['GitHubOidcProvider']['Properties'],
        );
        $this->assertSame([[
            'Effect' => 'Allow',
            'Principal' => ['Federated' => ['Ref' => 'GitHubOidcProvider']],
            'Action' => 'sts:AssumeRoleWithWebIdentity',
            'Condition' => ['StringEquals' => [
                'token.actions.githubusercontent.com:aud' => 'sts.amazonaws.com',
                'token.actions.githubusercontent.com:sub' => 'repo:reacti25/reacti:ref:refs/heads/aws-step1-server',
            ]],
        ]], $resources['ImagePushRole']['Properties']['AssumeRolePolicyDocument']['Statement']);
    }

    /** The push role can sign in to the registry and push to the one repository, nothing more. */
    #[Test]
    public function push_role_can_only_push_to_the_one_image_repository(): void
    {
        $role = self::template(self::SHARED)['Resources']['ImagePushRole']['Properties'];
        $statements = array_column($role['Policies'][0]['PolicyDocument']['Statement'], null, 'Sid');

        $this->assertSame(['AssumeRolePolicyDocument', 'Policies'], array_keys($role));
        $this->assertCount(1, $role['Policies']);
        $this->assertSame(['EcrLogin', 'EcrPush'], array_keys($statements));
        $this->assertSame([
            'ecr:BatchCheckLayerAvailability', 'ecr:InitiateLayerUpload', 'ecr:UploadLayerPart',
            'ecr:CompleteLayerUpload', 'ecr:PutImage', 'ecr:BatchGetImage',
        ], $statements['EcrPush']['Action']);
        $this->assertSame(['Fn::GetAtt' => ['Repository', 'Arn']], $statements['EcrPush']['Resource']);
    }

    /** The push workflow runs only for the branch the role trusts, holds only the two rights it needs, pins every action to a commit, and keeps the account number out of this public repo. */
    #[Test]
    public function image_push_workflow_runs_only_on_the_aws_branch_with_two_permissions(): void
    {
        $workflow = file_get_contents(self::DIR.'../../.github/workflows/aws-image.yml');
        preg_match('/^on:\n((?: .*\n)+)/m', $workflow, $trigger);
        preg_match_all('/^ *permissions:\n((?: +.*\n)+)/m', $workflow, $permissions);
        preg_match_all('/uses: \S+/', $workflow, $actions);

        $this->assertSame(
            "  push:\n    branches: [aws-step1-server]\n    paths:\n      - 'backend/**'\n      - '.github/workflows/aws-image.yml'\n",
            $trigger[1],
        );
        $this->assertSame(["  contents: read\n  id-token: write\n"], $permissions[1]);
        $this->assertCount(2, $actions[0]);
        $this->assertSame([], preg_grep('/@[0-9a-f]{40}$/', $actions[0], PREG_GREP_INVERT));
        $this->assertDoesNotMatchRegularExpression('/(?<![0-9a-f])\d{12}(?![0-9a-f])/', $workflow);
    }

    /**
     * Decodes one template. A syntax error throws, which fails the test with the parser's message.
     *
     * @return array<string, mixed>
     */
    private static function template(string $file): array
    {
        return json_decode(file_get_contents(self::DIR.$file), true, 512, JSON_THROW_ON_ERROR);
    }

    /**
     * Every array inside $node at any depth, the node itself first.
     *
     * @return iterable<array<array-key, mixed>>
     */
    private static function nodes(mixed $node): iterable
    {
        if (! is_array($node)) {
            return;
        }
        yield $node;
        foreach ($node as $child) {
            yield from self::nodes($child);
        }
    }

    /**
     * Every value stored under $key anywhere in $tree, for example each Ref target.
     *
     * @return list<mixed>
     */
    private static function valuesOf(array $tree, string $key): array
    {
        $values = [];
        foreach (self::nodes($tree) as $node) {
            if (array_key_exists($key, $node)) {
                $values[] = $node[$key];
            }
        }

        return $values;
    }

    /**
     * Names inside ${...} of every Fn::Sub in $tree, without each Sub's own variables and ${!Literal} escapes.
     *
     * @return list<string>
     */
    private static function subVariables(array $tree): array
    {
        $names = [];
        foreach (self::valuesOf($tree, 'Fn::Sub') as $sub) {
            [$text, $own] = is_array($sub) ? $sub : [$sub, []];
            preg_match_all('/\$\{([^!}][^}]*)\}/', $text, $matches);
            $names = [...$names, ...array_diff($matches[1], array_keys($own))];
        }

        return array_values(array_unique($names));
    }

    /**
     * Every "Resource.Attribute" the template reads, through Fn::GetAtt or ${Resource.Attribute}.
     *
     * @return list<string>
     */
    private static function attributeReads(array $template): array
    {
        $viaGetAtt = array_map(
            fn (array|string $target): string => is_array($target) ? implode('.', $target) : $target,
            self::valuesOf($template, 'Fn::GetAtt'),
        );
        $viaSub = array_filter(self::subVariables($template), fn (string $name): bool => str_contains($name, '.'));

        return [...$viaGetAtt, ...$viaSub];
    }

    /**
     * Everything a Ref or a plain ${Name} may point at: parameters, resources, pseudo parameters.
     *
     * @return list<string>
     */
    private static function names(array $template): array
    {
        return [
            ...array_keys($template['Parameters'] ?? []),
            ...array_keys($template['Resources']),
            ...self::PSEUDO_PARAMETERS,
        ];
    }

    /**
     * The template's resources of one type, keyed by logical id.
     *
     * @return array<string, array<string, mixed>>
     */
    private static function ofType(array $template, string $type): array
    {
        return array_filter($template['Resources'], fn (array $resource): bool => $resource['Type'] === $type);
    }

    /**
     * Every inbound rule, written inside a security group or as its own resource, with the group's logical id under 'Group'.
     *
     * @return list<array<string, mixed>>
     */
    private static function ingressRules(array $template): array
    {
        $rules = [];
        foreach ($template['Resources'] as $id => $resource) {
            $properties = $resource['Properties'] ?? [];
            if ($resource['Type'] === 'AWS::EC2::SecurityGroupIngress') {
                $group = $properties['GroupId']['Ref'] ?? $properties['GroupId']['Fn::GetAtt'][0] ?? $id;
                $rules[] = ['Group' => $group] + array_diff_key($properties, ['GroupId' => 0]);
            }
            foreach ($properties['SecurityGroupIngress'] ?? [] as $rule) {
                $rules[] = ['Group' => $id] + $rule;
            }
        }

        return $rules;
    }
}
