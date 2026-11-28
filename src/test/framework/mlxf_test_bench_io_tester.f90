!@descr: tests of the benchmark records (mlxf_test_bench_io): the header lines as SIMPLE's reports write them, two records appended and read back, the stages' shares
! The expected lines are written out here letter for letter; the file is made in the working directory and deleted.
module mlxf_test_bench_io_tester
use, intrinsic :: iso_fortran_env, only: real64
use mlxf_test_defs,     only: BENCH_HEADER
use mlxf_test_bench_io, only: bench_record, read_bench_records
use mlxf_test_utils,    only: assert_true, assert_int
implicit none
private
public :: run_all_test_bench_io_tests

contains

    subroutine run_all_test_bench_io_tests
        write(*,'(a)') '**** running all test_bench_io tests ****'
        call test_write_read()
    end subroutine run_all_test_bench_io_tests

    subroutine test_write_read
        type(bench_record)              :: rec
        type(bench_record), allocatable :: back(:)
        character(len=:),   allocatable :: msg
        character(len=256)              :: lines(8)
        integer                         :: st, u, i, ios
        write(*,'(a)') 'test_write_read'
        call rec%new('WORKFLOW_NULL_CPU', 2)
        call rec%add('workflow', 'null')
        call rec%add_stage('arith', 3._real64)
        call rec%add_stage('copy', 1._real64)
        call rec%add('a label longer than sixteen', 'kept whole')
        call assert_true(rec%file_name() == 'WORKFLOW_NULL_CPU_BENCH_PART2.txt', 'a record''s file is '// &
            &'<FAMILY>_BENCH_PART<p>.txt')
        open(newunit=u, file=rec%file_name(), status='replace')
        close(u, status='delete')
        call rec%write('.', st)
        call assert_int(0, st, 'a record is written')
        call rec%new('WORKFLOW_NULL_CPU', 2)
        call rec%add('workflow', 'null')
        call rec%write('.', st)
        call assert_int(0, st, 'a second record is appended')
        open(newunit=u, file=rec%file_name(), action='read', status='old')
        do i = 1, size(lines)
            read(u, '(a)', iostat=ios) lines(i)
            if( ios /= 0 ) lines(i) = '<end of file>'
        end do
        close(u)
        call assert_true(trim(lines(1)) == '*** BENCHMARK RECORD ***' .and. trim(lines(2)) == &
            &'record family    : WORKFLOW_NULL_CPU' .and. trim(lines(3)) == 'record partition : 2', 'the header''s '// &
            &'three lines are SIMPLE''s')
        call assert_true(trim(lines(4)) == 'workflow         : null', 'a label is padded to the header''s width')
        call assert_true(trim(lines(5)) == 'arith            : 3.000000E+00 s ( 75.00 %)' .and. trim(lines(6)) == &
            &'copy             : 1.000000E+00 s ( 25.00 %)', 'a stage''s line holds its seconds and its share')
        call assert_true(trim(lines(7)) == 'a label longer than sixteen : kept whole', 'a long label is kept whole')
        call assert_true(trim(lines(8)) == BENCH_HEADER, 'the second record follows the first')
        call read_bench_records(rec%file_name(), back, msg)
        call assert_true(len(msg) == 0, 'the file is read back: '//msg)
        call assert_int(2, size(back), 'two records are read back')
        if( size(back) == 2 )then
            call assert_true(back(1)%family == 'WORKFLOW_NULL_CPU' .and. back(1)%partition == 2 .and. &
                &back(2)%partition == 2, 'the records'' family and partition are read back')
            call assert_int(4, back(1)%nlines(), 'the first record''s four lines are read back')
            call assert_true(back(1)%get('copy') == '1.000000E+00 s ( 25.00 %)' .and. back(1)%get('workflow') == &
                &'null' .and. back(1)%get('a label longer than sixteen') == 'kept whole' .and. &
                &back(1)%get('absent') == '', 'the lines'' values are read back by their labels')
            call assert_int(1, back(2)%nlines(), 'the second record''s line is read back')
        endif
        open(newunit=u, file=rec%file_name(), status='old')
        close(u, status='delete')
        call read_bench_records(rec%file_name(), back, msg)
        call assert_true(len(msg) > 0 .and. size(back) == 0, 'a missing file is reported')
    end subroutine test_write_read

end module mlxf_test_bench_io_tester
