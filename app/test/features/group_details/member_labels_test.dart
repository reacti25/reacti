// The words on a group member row: the name without a "null", and the role
// as a person would write it.
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/group_details/presentation/group_details_screen.dart';

void main() {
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
