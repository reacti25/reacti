// The words on a group member row: the name without a "null", and the role
// as a person would write it.
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/group_details/model/group_details_response.dart';
import 'package:reacti_app/features/group_details/presentation/group_details_screen.dart';

void main() {
  test('the role comes from the member list, "member" when absent', () {
    final members = [
      Member(role: 'owner', user: Creator(id: 1)),
      Member(role: 'admin', user: Creator(id: 2)),
      Member(user: Creator(id: 3)),
    ];
    expect(groupRoleOf(1, members), 'owner');
    expect(groupRoleOf(2, members), 'admin');
    expect(groupRoleOf(3, members), 'member');
    expect(groupRoleOf(9, members), 'member');
    expect(groupRoleOf(1, null), 'member');
  });

  test('the name is the parts that exist, joined by a space', () {
    expect(memberDisplayName('Dana', 'Levi'), 'Dana Levi');
    expect(memberDisplayName('Dana', null), 'Dana');
    expect(memberDisplayName(null, 'Levi'), 'Levi');
    expect(memberDisplayName(' Dana ', ''), 'Dana');
    expect(memberDisplayName(null, null), '');
  });

  test('the role badge starts with a capital letter', () {
    expect(memberRoleLabel('owner'), 'Owner');
    expect(memberRoleLabel('admin'), 'Admin');
    expect(memberRoleLabel(''), '');
  });
}
